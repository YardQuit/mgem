#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the list of keyboard layouts that a password of Latin letters cannot be typed with, by asking libxkbcommon.

    latin_layouts.py         check
    latin_layouts.py make    write the list again, after a new version of xkeyboard-config

The layouts that were asked about are in tests/known_layouts.txt. Those that another version has added are told of,
and those that it no longer has are passed over. Needs no screen: "dev run tests/latin_layouts.py".
"""
import ctypes
import re
import string
import sys
import xml.etree.ElementTree as ElementTree
from pathlib import Path

LIST = Path(__file__).resolve().parent.parent / "qml/Mgem/Settings/NoLatin.js"
KNOWN = Path(__file__).resolve().parent / "known_layouts.txt"
RULES = Path("/usr/share/X11/xkb/rules")

xkb = ctypes.CDLL("libxkbcommon.so.0")
xkb.xkb_context_new.restype = ctypes.c_void_p
xkb.xkb_context_set_log_level.argtypes = [ctypes.c_void_p, ctypes.c_int]
xkb.xkb_keymap_new_from_names.restype = ctypes.c_void_p
xkb.xkb_keymap_new_from_names.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int]
xkb.xkb_keymap_unref.argtypes = [ctypes.c_void_p]
xkb.xkb_keymap_num_levels_for_key.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32]
xkb.xkb_keymap_key_get_syms_by_level.argtypes = [
    ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32, ctypes.POINTER(ctypes.POINTER(ctypes.c_uint32))]
CONTEXT = xkb.xkb_context_new(0)
xkb.xkb_context_set_log_level(CONTEXT, 0)


class Names(ctypes.Structure):
    """What libxkbcommon makes a keymap from."""
    _fields_ = [(name, ctypes.c_char_p) for name in ("rules", "model", "layout", "variant", "options")]


def lacks_latin(layout, variant):
    """Says whether a layout lacks one of the letters from a to z, or has them all behind AltGr, where a person who
    does not know of it finds none. One that xkeyboard-config names but does not have lacks nothing."""
    names = Names(b"evdev", b"pc105", layout.encode(), variant.encode(), b"")
    keymap = xkb.xkb_keymap_new_from_names(CONTEXT, ctypes.byref(names), 0)
    if not keymap:
        return False
    plain, behind, symbols = set(), set(), ctypes.POINTER(ctypes.c_uint32)()
    for key in range(8, 256):
        for level in range(xkb.xkb_keymap_num_levels_for_key(keymap, key, 0)):
            count = xkb.xkb_keymap_key_get_syms_by_level(keymap, key, 0, level, ctypes.byref(symbols))
            # The first two are the key by itself and with Shift.
            (plain if level < 2 else behind).update(chr(symbols[at]) for at in range(count) if symbols[at] < 128)
    xkb.xkb_keymap_unref(keymap)
    wanted = set(string.ascii_lowercase)
    return not wanted <= plain | behind or not wanted & plain


def layouts():
    """Yields the layout and variant of all that xkeyboard-config has."""
    for rules in ("evdev.xml", "evdev.extras.xml"):
        for layout in ElementTree.parse(RULES / rules).iterfind("layoutList/layout"):
            name = layout.findtext("configItem/name")
            yield name, ""
            for variant in layout.iterfind("variantList/variant/configItem/name"):
                yield name, variant.text


def text(names):
    """Returns the file with these names in it."""
    lines, line = [], ""
    for name in sorted(names):
        if len(line) + len(name) > 95:
            lines.append(line)
            line = ""
        line += name + " "
    lines.append(line)
    joined = "\"\n    + \"".join(lines).rstrip()
    return f"""// SPDX-License-Identifier: GPL-3.0-or-later
// Written by tests/latin_layouts.py make.
.pragma library

/** The keyboard layouts that lack some of the letters from a to z or have them only with AltGr, by xkeyboard-config. */
const names = new Set(("{joined}").split(" "));
"""


def main():
    """Checks the list or writes it."""
    lacking = {f"{layout}({variant})" if variant else layout: lacks_latin(layout, variant)
               for layout, variant in layouts()}
    if sys.argv[1:] == ["make"]:
        LIST.write_text(text(name for name, lacks in lacking.items() if lacks))
        KNOWN.write_text("\n".join(sorted(lacking)) + "\n")
        return
    known = set(KNOWN.read_text().split())
    listed = set(" ".join(re.findall('"([^"]+)"', LIST.read_text())).split())
    both = known & set(lacking)
    wrong = sorted(name for name in both if lacking[name] != (name in listed))
    for name in sorted(set(lacking) - known):
        print(f"New: {name}" + (", without Latin letters" if lacking[name] else ""))
    if len(both) > 500 and not wrong and listed <= known:
        print(f"PASS the list fits the {len(both)} layouts that it is made from and that are here")
    else:
        print(f"FAIL {LIST.name} does not fit the {len(both)} layouts: {' '.join(wrong)}. Run latin_layouts.py make")
        sys.exit(1)


main()
