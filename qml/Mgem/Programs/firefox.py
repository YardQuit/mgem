#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Says whether Firefox has the desktop's title bar, in the profiles of the person.

    firefox.py desktop    the desktop's title bar, as with "Title Bar" in Firefox's Customize Toolbar
    firefox.py own        Firefox's own again, where "desktop" was said before

A line of ours in a profile's user.js says it, which Firefox reads when it starts. The other
lines stay as they are. After "own" the line sets the usual value once, since Firefox keeps the
last one, and goes when that has been done: the choice in Firefox works again then."""
import configparser
import os
import re
import sys
import tempfile

NAME = b"browser.tabs.inTitlebar"
MARK = b" // MGEM"
# 0 is the desktop's title bar, and 2 leaves it to Firefox, as in a new profile.
DESKTOP, OWN = (b'user_pref("%s", %d);%s\n' % (NAME, value, MARK) for value in (0, 2))
KEPT = re.compile(rb'^user_pref\("' + re.escape(NAME) + rb'", *0\);', re.MULTILINE)


def profiles():
    """Returns the folders of the person's profiles, those of Firefox from Flathub too."""
    home = os.path.expanduser("~")
    config = os.environ.get("XDG_CONFIG_HOME") or home + "/.config"
    flatpak = home + "/.var/app/org.mozilla.firefox"
    found = set()
    for base in (home + "/.mozilla/firefox", config + "/mozilla/firefox", flatpak + "/.mozilla/firefox",
                 flatpak + "/config/mozilla/firefox"):
        listed = configparser.RawConfigParser(strict=False)
        try:
            listed.read(base + "/profiles.ini", encoding="utf-8")
        except (configparser.Error, OSError, UnicodeDecodeError):
            continue
        for section in listed.sections():
            path = listed.get(section, "Path", fallback="") if section.startswith("Profile") else ""
            folder = os.path.realpath(os.path.join(base, path))
            if path and os.path.isdir(folder):
                found.add(folder)
    return sorted(found)


def read(path):
    """Returns what is in a file, and nothing when there is none."""
    try:
        with open(path, "rb") as file:
            return file.read()
    except FileNotFoundError:
        return b""


def change(folder, desktop):
    """Changes the user.js of a profile, when that is needed."""
    # It can be a link to a file that is kept elsewhere.
    place = os.path.realpath(folder + "/user.js")
    before = read(place)
    lines = before.splitlines(keepends=True)
    ours = [line for line in lines if line.rstrip().endswith(MARK) and NAME in line]
    rest = b"".join(line for line in lines if line not in ours)
    line = b""
    if desktop:
        line = DESKTOP
    elif ours and KEPT.search(read(folder + "/prefs.js")):
        line = OWN
    if line and rest and not rest.endswith(b"\n"):
        rest += b"\n"
    after = rest + line
    if after == before:
        return
    if not after:
        os.remove(place)
        return
    # Put in place only when it is whole.
    handle, new = tempfile.mkstemp(dir=os.path.dirname(place), prefix=".user.js.")
    try:
        with os.fdopen(handle, "wb") as file:
            file.write(after)
            file.flush()
            os.fsync(file.fileno())
        os.chmod(new, os.stat(place).st_mode & 0o777 if before else 0o600)
        os.replace(new, place)
    except BaseException:
        os.unlink(new)
        raise


def main():
    if sys.argv[1:] not in (["desktop"], ["own"]):
        sys.exit("firefox.py desktop | own")
    failed = False
    for folder in profiles():
        try:
            change(folder, sys.argv[1] == "desktop")
        except OSError as error:
            print(f"The title bar of Firefox is not set in {folder}: {error.strerror}", file=sys.stderr)
            failed = True
    sys.exit(failed)


main()
