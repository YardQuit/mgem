# SPDX-License-Identifier: GPL-3.0-or-later
"""Takes what is needed out of what background programs say, as GVariants, in short pieces. All of it comes from outside
and can be of any size and of the wrong type. What is too large is never worked on as a whole."""
import os
import re
import sys
import unicodedata

from gi.repository import GLib

sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../Keys"))
from keeping import seen  # noqa: E402

# Letters in a name, an id and a line of a menu, and bytes in the path of an icon.
MOST_NAME, MOST_ID, MOST_TEXT, MOST_PATH = 40, 60, 60, 4000
# Lines of a menu, and what a program or a line may say of itself.
MOST_LINES, MOST_PROPERTIES = 500, 100
# Points along the side of a picture, how many sizes of one are looked at, and the side that is large enough.
MOST_SIDE, MOST_SIZES, ENOUGH = 1024, 16, 64
# How many signs may sit on one letter.
MOST_SIGNS = 3
ICON = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+@ -]{0,199}")
ENDINGS = (".png", ".svg", ".xpm", ".ico")


def start(value, most):
    """Returns the first bytes of a string as text, or an empty one for anything that is no string."""
    if value is None or value.get_type_string() not in ("s", "o"):
        return ""
    data = GLib.Bytes.new_from_bytes(value.get_data_as_bytes(), 0, min(most, value.get_size())).get_data() or b""
    return data.decode(errors="ignore").rstrip("\0")


def text(value, most, mnemonic=False):
    """Returns a string on one line, without letters that cannot be seen. A letter that is as wide as several counts as
    these. With "mnemonic" an underscore marks the letter after it, as in a menu, and is left out."""
    given = start(value, 16 * most)
    if mnemonic:
        given = re.sub(r"_(.?)", r"\1", given, flags=re.S)
    shown, room, signs = [], most, 0
    for letter in " ".join(seen(re.sub(r"\s", " ", given)).split()):
        signs = signs + 1 if unicodedata.category(letter)[0] == "M" else 0
        if signs > MOST_SIGNS:
            continue
        room -= len(unicodedata.normalize("NFKC", letter))
        if room < 0:
            return "".join(shown).rstrip() + "\u2026"
        shown.append(letter)
    return "".join(shown)


def flag(value, usual=False):
    return value.get_boolean() if value is not None and value.get_type_string() == "b" else usual


def properties(value):
    """Returns a function that gives what is under a name in a dictionary from a program, or None."""
    if value.get_type_string() != "a{sv}" or value.n_children() > MOST_PROPERTIES:
        return lambda name: None
    return lambda name: value.lookup_value(name, None)


def lasting(name):
    """Returns the part of an id that is the same each time: without the numbers that some programs put in it."""
    return re.sub(r"[-_ .]*\d{2,}|[-_ .]+\d+$", "", name)


def key(program, name):
    """Returns what the choice for a program is kept under, by the program that runs and the id that it gives."""
    own = lasting(name)
    return " ".join(part for part in (program, own if own.lower() != program.lower() else "") if part)


def names(told, program):
    """Returns the id that a program gives and the name to show for it."""
    given, tooltip = text(told("Id"), MOST_ID), told("ToolTip")
    title = tooltip.get_child_value(2) if tooltip and tooltip.get_type_string() == "(sa(iiay)ss)" else None
    known = [text(told("Title"), MOST_NAME), text(title, MOST_NAME), given if lasting(given) == given else "",
             program[:MOST_NAME], given, "?"]
    return given, next(filter(None, known))[:MOST_NAME]


def files(name, folder):
    """Returns the paths that the icon of a program can have, when it names one itself or has a folder of its own."""
    # Only the last part counts in a folder, so that it does not lead out of it.
    last = name.rpartition("/")[2]
    path = name if name.startswith("/") else f"{folder}/{last}" if folder.startswith("/") and last else ""
    return [] if not path else [path] if path.lower().endswith(ENDINGS) else [path + ".png", path + ".svg"]


def pixels(value):
    """Returns the width, the height and the bytes of a picture that a program sends: the smallest that is large enough,
    or else the largest. One whose size is not that of its bytes is none."""
    if value is None or value.get_type_string() != "a(iiay)":
        return None
    found = []
    for one in map(value.get_child_value, range(min(MOST_SIZES, value.n_children()))):
        width, height, data = one.get_child_value(0).get_int32(), one.get_child_value(1).get_int32(), one.get_child_value(2)
        if 0 < width <= MOST_SIDE and 0 < height <= MOST_SIDE and data.get_size() == width * height * 4:
            found.append((width, height, data))
    if not found:
        return None
    large = [one for one in found if min(one[:2]) >= ENOUGH]
    width, height, data = min(large, key=lambda one: one[0]) if large else max(found, key=lambda one: one[0])
    return width, height, data.get_data_as_bytes().get_data()


def icon(told, attention):
    """Returns the name of the icon of a program, for the icon theme, the paths where it may be instead, and its
    picture, as pixels() does."""
    kind = "Attention" if attention and (start(told("AttentionIconName"), 1) or pixels(told("AttentionIconPixmap"))) else ""
    # One byte more tells a path that was cut.
    name, folder = (start(told(what), MOST_PATH + 1) for what in (f"{kind}IconName", "IconThemePath"))
    whole = max(len(name), len(folder)) <= MOST_PATH
    return (name if ICON.fullmatch(name) else "", files(name, folder) if whole else [],
            pixels(told(f"{kind}IconPixmap")))


def lines(layout):
    """Returns the lines of a menu, as GetLayout answers them for one level, or None when that is no menu."""
    if layout.get_type_string() != "(u(ia{sv}av))":
        return None
    children, found = layout.get_child_value(1).get_child_value(2), []
    for at in range(min(MOST_LINES, children.n_children())):
        child = children.get_child_value(at).get_variant()
        if child.get_type_string() != "(ia{sv}av)":
            continue
        told = properties(child.get_child_value(1))
        if not flag(told("visible"), True):
            continue
        if start(told("type"), 20) == "separator":
            found.append({"divides": True})
            continue
        state = told("toggle-state")
        found.append({"id": child.get_child_value(0).get_int32(), "text": text(told("label"), MOST_TEXT, True),
                      "off": not flag(told("enabled"), True), "more": start(told("children-display"), 20) == "submenu",
                      "ticked": state is not None and state.get_type_string() == "i" and state.get_int32() == 1})
    return found
