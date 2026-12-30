# SPDX-License-Identifier: GPL-3.0-or-later
"""Finds the files of an icon by its name in the icon theme, as freedesktop.org's Icon Theme Specification has it.
Folders in the home folder come first, and anybody can have put anything there: this only looks which files there are, and reads
none but the index of a theme."""
import contextlib
import functools
import os
import sys

from gi.repository import Gio, GLib

sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../Keys"))
import keeping  # noqa: E402

ENDINGS = (".svg", ".png")
# Themes that one can lead to, and folders of a theme that are looked at.
MOST_THEMES, MOST_FOLDERS = 20, 2000


def bases():
    """Returns the folders that themes are in, the first counts most."""
    return [os.path.join(GLib.get_home_dir(), ".icons"),
            *(os.path.join(data, "icons") for data in (GLib.get_user_data_dir(), *GLib.get_system_data_dirs()))]


def index(name):
    """Returns what a theme says of itself, by the first of its folders that has an index."""
    found = GLib.KeyFile()
    for base in bases():
        with contextlib.suppress(keeping.Refused, GLib.Error):
            text = keeping.read(os.path.join(base, name, "index.theme"))
            found.load_from_bytes(GLib.Bytes.new(text), GLib.KeyFileFlags.NONE)
            break
    return found


def listed(found, key):
    """Returns a list in the index of a theme, or an empty one."""
    with contextlib.suppress(GLib.Error, UnicodeDecodeError):
        words = [word.strip() for word in found.get_string("Icon Theme", key).split(",")]
        # Each is a folder below, and not one elsewhere.
        return [word for word in words if word and not word.startswith("/") and ".." not in word.split("/")]
    return []


def themes():
    """Returns the themes to look in, each with its index: the chosen one, those that it leads to, and hicolor."""
    chosen = Gio.Settings.new("org.gnome.desktop.interface").get_string("icon-theme")
    waiting, found = [chosen] if "/" not in chosen else [], {}
    while waiting and len(found) < MOST_THEMES:
        name = waiting.pop(0)
        if name not in found and name != "hicolor":
            found[name] = index(name)
            waiting = listed(found[name], "Inherits") + waiting
    return [*found.items(), ("hicolor", index("hicolor"))]


def distance(found, folder, side):
    """Returns how far the icons in a folder of a theme are from a size, those that are too small being farthest."""
    def number(key, usual):
        try:
            return found.get_integer(folder, key)
        except GLib.Error:
            return usual
    size, scale = number("Size", 0), number("Scale", 1)
    least, most = size, size
    with contextlib.suppress(GLib.Error, UnicodeDecodeError):
        if found.get_string(folder, "Type") == "Scalable":
            least, most = number("MinSize", size), number("MaxSize", size)
    return most * scale < side, max(0, least * scale - side, side - most * scale)


@functools.cache
def folders(side):
    """Returns the folders that are there to look in, the best first for a picture that is "side" points wide."""
    found = []
    for theme, told in themes():
        there = [base for base in bases() if os.path.isdir(os.path.join(base, theme))]
        found += [path for folder in sorted(listed(told, "Directories")[:MOST_FOLDERS],
                                            key=lambda folder: distance(told, folder, side))
                  for base in there if os.path.isdir(path := os.path.join(base, theme, folder))]
    return [*found, *bases(), "/usr/share/pixmaps"]


def files(name, side):
    """Yields the paths of the icon with this name, the best first for a picture that is "side" points wide. Which themes
    and folders there are is looked up once."""
    for folder in folders(side):
        for ending in ENDINGS:
            if os.path.exists(path := os.path.join(folder, name + ending)):
                yield path
