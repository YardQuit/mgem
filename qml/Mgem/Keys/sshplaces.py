# SPDX-License-Identifier: GPL-3.0-or-later
"""What the person's own files of SSH say of where a key is used. It is read here and not by "ssh -G", as the settings
can name programs, which that would start."""
import glob
import os
import re
import shlex
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../Files"))
from authorized import is_remark, parse, signs  # noqa: E402
from keeping import Refused, read, seen, shortened  # noqa: E402

# Files of settings that are read, bytes of one, and names that are told of for one key.
MOST_FILES, MOST_SETTINGS, MOST_HOSTS = 50, 1_000_000, 20
WORD = re.compile(r"([A-Za-z]+)(?:[ \t]*=|[ \t])[ \t]*")


def whole(path, folder):
    """Returns a path in the settings as one from the root."""
    home = os.path.expanduser("~")
    return os.path.join(folder, re.sub(r"^~(?=/)|%d|\$\{HOME\}", lambda _: home, path))


def identities(path, folder, seen_files, host="*"):
    """Yields each host in a file of settings, or in those that it names, with the file of a key that is for it."""
    if path in seen_files or len(seen_files) >= MOST_FILES:
        return
    seen_files.add(path)
    try:
        data = read(path)
    except Refused:
        return
    if len(data) > MOST_SETTINGS:
        return
    for line in map(str.strip, os.fsdecode(data).split("\n")):
        found = WORD.match(line)
        if not found:
            continue
        word, rest = found[1].lower(), line[found.end():]
        if word in ("host", "match"):
            host = rest if word == "host" else "Match " + rest
            continue
        if word not in ("identityfile", "include"):
            continue
        try:
            named = [whole(one, folder) for one in shlex.split(rest)]
        except ValueError:
            continue
        for one in named:
            if word == "identityfile":
                yield host, one
            else:
                for file in sorted(glob.glob(one)):
                    yield from identities(file, folder, seen_files, host)


def hosts(folder):
    """Returns the hosts that the settings in a folder have a key for, as a list for each file of a key, named by its
    real path without ".pub"."""
    used = {}
    for host, path in identities(os.path.join(folder, "config"), folder, set()):
        names = used.setdefault(os.path.realpath(path.removesuffix(".pub")), [])
        name = shortened(seen(host))
        if name not in names and len(names) < MOST_HOSTS:
            names.append(name)
    return used


def admitted(folder):
    """Returns the keys that may log in to this account, in base64. One that only signs others is not among them."""
    keys = set()
    for name in ("authorized_keys", "authorized_keys2"):
        try:
            lines = read(os.path.join(folder, name)).split(b"\n")
        except Refused:
            continue
        found = [parse(line) for line in lines if not is_remark(line)]
        keys.update(key.decode() for options, _, key, _ in filter(None, found) if not signs(options))
    return keys
