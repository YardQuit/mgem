# SPDX-License-Identifier: GPL-3.0-or-later
"""What the person's own files of SSH say of where a key is used. It is read here and not by "ssh -G", as the settings
can name programs, which that would start."""
import fnmatch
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
# How deep OpenSSH follows one file of settings into another, and files that are looked into for that.
MOST_INCLUDES, MOST_INCLUDED = 16, 1000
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
    for word, rest in lines(path):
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


def lines(path):
    """Yields the word and the rest of each line of a file of settings, or nothing when it cannot be read."""
    try:
        data = read(path)
    except Refused:
        return
    if len(data) > MOST_SETTINGS:
        return
    for line in map(str.strip, os.fsdecode(data).split("\n")):
        found = WORD.match(line)
        if found:
            yield found[1].lower(), line[found.end():]


def pattern(word, folder):
    """Returns a path or a pattern that follows "Include" as one from the root. What is only known when ssh runs stands
    for anything."""
    home = os.path.expanduser("~")
    word = re.sub(r"\$\{([^}]*)\}", lambda found: os.environ.get(found[1], "*"), word)
    word = re.sub(r"%(.)", lambda found: {"%": "%", "d": home}.get(found[1], "*"), word)
    # glob(3) takes a letter after a backslash for itself, and "[^" as "[!".
    word = re.sub(r"\\(.)", r"[\1]", word).replace("[^", "[!")
    return os.path.join(folder, os.path.expanduser(word))


def includes(folder):
    """Returns the patterns of the files that the settings in a folder read as more settings, as OpenSSH finds them."""
    found, seen_files, files = [], set(), [os.path.join(folder, "config")]
    for _ in range(MOST_INCLUDES + 1):
        following = []
        for file in files:
            if file in seen_files or len(seen_files) >= MOST_INCLUDED:
                continue
            seen_files.add(file)
            for word, rest in lines(file):
                if word != "include":
                    continue
                try:
                    named = shlex.split(rest)
                except ValueError:
                    continue
                for one in named:
                    if one.startswith("#"):
                        break
                    found.append(pattern(one, folder))
                    following += sorted(glob.glob(found[-1]))
        files = following
    return found


def settings_read(folder):
    """Returns a function that says of a path whether ssh would read a file there as more of its settings, by those in
    a folder. A key there stops ssh altogether."""
    patterns = [os.path.split(one) for one in includes(folder)]

    def reads(path):
        where, name = os.path.realpath(os.path.dirname(path)), os.path.basename(path)
        return any((last.startswith(".") or not name.startswith(".")) and fnmatch.fnmatchcase(name, last)
                   and any(os.path.realpath(one) == where for one in glob.glob(head)) for head, last in patterns)

    return reads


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
