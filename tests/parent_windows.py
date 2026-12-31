#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks in the sources that each window that asks something says which window it is about, by `parentWindow`. Without
that it may open away from that window, which does not become dim behind it. Needs no screen:
"dev run tests/parent_windows.py".
"""
import re
import sys
from pathlib import Path

TOP = Path(__file__).resolve().parent.parent
# What opens as a window of its own for one that is open already.
ASKING = ("Question", "NameQuestion", "LayoutName", "FilePicker", "ProgramChoice", "DrawingWindow", "OpenWith", "Signer")
# These are about the desktop, or nothing that is open.
ALONE = {"qml/Mgem/Keys/KeyReminder.qml", "qml/Mgem/Layout/SaveLayout.qml", "qml/Mgem/Shell/DesktopWindow.qml",
         "apps/shell.qml"}


def asked(text):
    """Returns the line, the name and the text of each window of these in a file, but not of the one that it is."""
    for found in re.finditer(rf"^( +)(?:(?:component )?\w+: )?({'|'.join(ASKING)}) {{(?:([^\n]*)}}$|$(.*?)^\1}})", text, re.M | re.S):
        yield text[:found.start()].count("\n") + 1, found[2], found[3] or found[4]


def main():
    count, failed = 0, False
    for folder in ("qml", "apps", "terminal/qml"):
        for path in sorted((TOP / folder).rglob("*.qml")):
            name = str(path.relative_to(TOP))
            for line, kind, body in asked(path.read_text(encoding="utf-8")):
                count += 1
                if name not in ALONE and "parentWindow:" not in body:
                    print(f"FAIL {name}:{line}: {kind} has no parentWindow")
                    failed = True
    if count < 40:
        print(f"FAIL only {count} windows that ask were found")
        failed = True
    if not failed:
        print(f"PASS each of {count} windows that ask says which window it is about")
    sys.exit(failed)


main()
