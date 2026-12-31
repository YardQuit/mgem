#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Says whether Firefox and Ladybird have the desktop's title bar, and which colours Ladybird has, in the profiles of
the person.

    browsers.py TITLE COLOURS

TITLE is "desktop" for the desktop's title bar, or "own" for the browser's own again, where "desktop" was said before.
COLOURS is one of Ladybird's colour themes, such as "harbor" or "neutral", or "own" to take back what was said before.

The browsers read it when they start, and all else in their files stays as it is. After "own" the usual value is set
once, since both keep the last one. When that has been done, the choice in the browser itself works again. A colour
theme that was chosen in Ladybird is never changed."""
import configparser
import errno
import glob
import json
import os
import re
import shutil
import sys
import tempfile

HOME = os.path.expanduser("~")
CONFIG = os.environ.get("XDG_CONFIG_HOME") or HOME + "/.config"
STATE = os.environ.get("XDG_STATE_HOME") or HOME + "/.local/state"

# Firefox: a line of ours in user.js, as "Title Bar" in Customize Toolbar sets it.
NAME = b"browser.tabs.inTitlebar"
MARK = b" // MGEM"
# 0 is the desktop's title bar, and 2 leaves it to Firefox, as in a new profile.
DESKTOP, OWN = (b'user_pref("%s", %d);%s\n' % (NAME, value, MARK) for value in (0, 2))
KEPT = re.compile(rb'^user_pref\("' + re.escape(NAME) + rb'", *0\);', re.MULTILINE)

# Ladybird: a value in its settings. It writes the whole file anew, so nothing of ours can stand there as a mark, and
# the profiles where we have set it are listed in a file of MGEM's.
VARIABLES, DRAWS = "configVariables", "ui.window.use_client_side_decorations"
TOLD = STATE + "/mgem/ladybird-title.json"
# The colour theme. Each profile that we have written it in has here what we wrote, and the values that stood there
# before and that a Ladybird which was open then can write back. Where the person has chosen, it has false.
COLOURED = STATE + "/mgem/ladybird-colours.json"
USUAL = "neutral"


def firefox_profiles():
    """Returns the folders of the person's profiles, those of Firefox from Flathub too."""
    flatpak = HOME + "/.var/app/org.mozilla.firefox"
    found = set()
    for base in (HOME + "/.mozilla/firefox", CONFIG + "/mozilla/firefox", flatpak + "/.mozilla/firefox",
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


def write(path, data):
    """Puts a file in place only when it is whole. One that was there keeps its rights, and stays if it is read-only."""
    if os.path.exists(path) and not os.access(path, os.W_OK):
        raise PermissionError(errno.EACCES, os.strerror(errno.EACCES))
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    handle, new = tempfile.mkstemp(dir=os.path.dirname(path), prefix="." + os.path.basename(path) + ".")
    try:
        with os.fdopen(handle, "wb") as file:
            file.write(data)
            file.flush()
            os.fsync(file.fileno())
        if os.path.exists(path):
            os.chmod(new, os.stat(path).st_mode & 0o777)
        os.replace(new, path)
    except BaseException:
        os.unlink(new)
        raise


def tell_firefox(folder, desktop):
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
    if after:
        write(place, after)
    else:
        os.remove(place)


def ladybird_profiles():
    """Returns the folders of the person's profiles. The usual one is among them before Ladybird has made it, as a new
    person would else have Ladybird's own title until the next login."""
    bases = CONFIG + "/Ladybird/Profiles", HOME + "/.var/app/org.ladybird.Ladybird/config/Ladybird/Profiles"
    found = {os.path.dirname(folder) for base in bases for folder in glob.glob(glob.escape(base) + "/*/")}
    if shutil.which("ladybird"):
        found.add(bases[0] + "/default")
    return sorted(found)


def told_profiles():
    """Returns the profiles of Ladybird where the title bar was set by us, and none when the list is damaged."""
    try:
        told = json.loads(read(TOLD))
    except ValueError:
        return []
    return told if isinstance(told, list) else []


def ladybird_settings(folder):
    """Returns where the settings of a profile are, and what they say."""
    place = os.path.realpath(folder + "/Settings.json")
    return place, json.loads(read(place) or b"{}")


def ladybird_title(folder, desktop):
    """Changes who draws the title bar in a profile, when that is needed."""
    told = told_profiles()
    place, settings = ladybird_settings(folder)
    variables = settings.setdefault(VARIABLES, {})
    draws = variables.get(DRAWS, True)
    # Where the person had chosen the desktop's in Ladybird itself, it is not ours to take away.
    if desktop and draws and folder not in told:
        write(TOLD, json.dumps([*told, folder]).encode())
    if desktop == draws and (desktop or folder in told):
        variables[DRAWS] = not desktop
        write(place, json.dumps(settings, ensure_ascii=False).encode())
    elif not desktop and folder in told:
        # An open Ladybird can have written the old value again after ours, so this waits until ours has stayed.
        write(TOLD, json.dumps([one for one in told if one != folder]).encode())


def coloured_profiles():
    """Returns what is known of the colours in each profile, and nothing when the file is damaged."""
    try:
        known = json.loads(read(COLOURED) or b"{}")
    except ValueError:
        return {}
    if not isinstance(known, dict):
        return {}
    return {folder: one for folder, one in known.items()
            if one is False or isinstance(one, dict) and "wrote" in one and isinstance(one.get("old"), list)}


def ladybird_is_open():
    """Whether the person has a Ladybird running."""
    for process in glob.glob("/proc/[0-9]*"):
        try:
            if os.stat(process).st_uid == os.getuid() and read(process + "/comm") == b"ladybird\n":
                return True
        except OSError:
            # It has ended meanwhile.
            pass
    return False


def ladybird_colours(folder, theme):
    """Changes the colour theme of a profile, when that is needed and the person has not chosen one."""
    known = coloured_profiles()
    before = known.get(folder)
    if before is False or before is None and theme == "own":
        return
    place, settings = ladybird_settings(folder)
    appearance = settings.setdefault("appearance", {})
    found = appearance.get("colorTheme", USUAL)

    def remember(entry):
        if entry is None:
            known.pop(folder, None)
        else:
            known[folder] = entry
        if entry != before:
            write(COLOURED, json.dumps(known).encode())

    # An open Ladybird does not read the file again, and writes all of it from memory at its next change. So a value
    # that stood there before ours, while one was open, is not taken for a choice.
    if found != (before["wrote"] if before else USUAL) and not (before and found in before["old"]):
        remember(False)
        return
    wanted = USUAL if theme == "own" else theme
    if before is None and found == wanted:
        return
    held = [one for one in (before["old"] if before else []) if one != wanted]
    if found != wanted:
        # Known before it is written, so that it is told apart also when the writing fails.
        entry = {"wrote": wanted, "old": held if found in held else [*held, found]}
        remember(entry)
        before, held = entry, entry["old"]
        appearance["colorTheme"] = wanted
        write(place, json.dumps(settings, ensure_ascii=False).encode())
    if ladybird_is_open():
        remember({"wrote": wanted, "old": held})
    else:
        remember(None if theme == "own" else {"wrote": wanted, "old": []})


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("desktop", "own"):
        sys.exit("browsers.py desktop|own COLOURS|own")
    title, colours = sys.argv[1] == "desktop", sys.argv[2]
    failed = False
    birds = ladybird_profiles()
    for what, name, folders, tell, wanted in (
            ("title bar", "Firefox", firefox_profiles(), tell_firefox, title),
            ("title bar", "Ladybird", birds, ladybird_title, title),
            ("colours", "Ladybird", birds, ladybird_colours, colours)):
        for folder in folders:
            try:
                tell(folder, wanted)
            except OSError as error:
                print(f"The {what} of {name} is not set in {folder}: {error.strerror}", file=sys.stderr)
                failed = True
            except (ValueError, AttributeError, TypeError):
                print(f"The {what} of {name} is not set in {folder}: its settings cannot be read", file=sys.stderr)
                failed = True
    sys.exit(failed)


main()
