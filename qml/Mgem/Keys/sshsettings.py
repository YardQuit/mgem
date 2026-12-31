# SPDX-License-Identifier: GPL-3.0-or-later
"""Changes the settings of SSH: a file of MGEM's own with the computers that a key is used for, and the names of key
files wherever they stand. All else that a person wrote stays as it is. sshplaces.py reads them."""
import fnmatch
import os
import re
import stat

from keeping import Refused, put, read, rewrite, run, seen, shortened
from sshplaces import WORD, lines, pattern, quoted, settings, ways, whole, words

# The file for the computers, in ~/.ssh.
OURS = "config_mgem"
BEGINNING = ("# The computers that a key was chosen for in MGEM's window Keys, which writes them here.\n"
             "# When one is chosen again, all from its Host to the next one is written anew.\n")
# The line in ~/.ssh/config that this needs.
INCLUDE = f"Include {OURS}\n".encode()
# The words before the file of a key, and what ssh fills in there that is not known here.
KEY_WORDS, FILLED_IN = ("identityfile", "certificatefile"), re.compile(r"(?<!%)(?:%%)*%[^%d]|\$\{(?!HOME\})")
# Seconds in which ssh has to say where a name leads.
SSH_PATIENCE = 10


def content(path):
    """Returns the bytes of a file of settings, or None when there is none."""
    return read(path) if os.path.lexists(path) else None


def may_write(path):
    """Refuses a file that is there without the right to write it, as "readonly"."""
    if os.path.exists(path) and not os.access(path, os.W_OK):
        raise Refused("readonly")


def write(path, data, was):
    """Writes a file of settings in place of one with the bytes "was", or as a new one when that is None."""
    path = os.path.realpath(path)
    if was is None:
        put(path, data, 0o600, False, lambda: None)
        return
    may_write(path)
    # ssh does not start with a file that others can write to.
    rewrite(path, data, was, stat.S_IMODE(os.stat(path).st_mode) & ~0o022)


def is_read(folder):
    """Returns whether ~/.ssh/config reads the file of MGEM's own before anything else that it says, as what is said
    first counts."""
    for _, word, rest in lines(os.path.join(folder, "config")):
        if word != "include":
            return False
        if any(fnmatch.fnmatchcase(os.path.join(folder, OURS), pattern(one, folder))
               for one in words(rest)):
            return True
    return False


def without(text, name):
    """Returns the text of a file of settings without what it says under a "Host" of this name alone."""
    kept, dropping = [], False
    for line in text.split("\n"):
        found = WORD.match(line.strip())
        if found and found[1].lower() in ("host", "match"):
            dropping = found[1].lower() == "host" and words(line.strip()[found.end():]) == [name]
        if not dropping:
            kept.append(line)
    return "\n".join(kept).rstrip() + "\n"


def use_for(folder, name, address, account, port, key, agreed):
    """Writes that ssh reaches an address by a name, with this account, port and key, which is the file as quoted() has
    it. The line in ~/.ssh/config that this needs is written only when that is agreed to, and else refused as "line"."""
    config, ours = os.path.join(folder, "config"), os.path.join(folder, OURS)
    ready = is_read(folder)
    if not ready and not agreed:
        raise Refused("line")
    if not ready:
        # Before anything is written.
        may_write(config)
    before, there = content(config), content(ours)
    says = [f"Host {name}", f"    HostName {address}", f"    User {account}",
            f"    Port {port}", f"    IdentityFile {key}", "    IdentitiesOnly yes"]
    text = without(os.fsdecode(there), name) if there else BEGINNING
    write(ours, os.fsencode(text + "\n" + "\n".join(says) + "\n"), there)
    if not ready:
        write(config, INCLUDE + (before or b""), before)


def in_the_way(folder, name, address, account, port, path):
    """Asks ssh where a name leads, and returns what is otherwise than it was given to use_for(), with what holds: some
    of "address", "account" and "port", "key" when the file at this path is not used, and "said" alone when ssh does not
    take its settings."""
    said, found = [], {}
    try:
        code, out = run(["/usr/bin/ssh", "-G", "--", name], patience=SSH_PATIENCE,
                        hear=lambda line, _: said.append(line) and False, settings={"LC_ALL": "C.UTF-8"})
    except Refused:
        return {"said": ""}
    if code != 0:
        return {"said": shortened(seen(said[0] if said else ""))}
    for line in os.fsdecode(out).split("\n"):
        word, _, rest = line.partition(" ")
        found.setdefault(word, []).append(rest)
    but = {what: shortened(seen(found.get(word, [""])[0])) for what, word, wanted in (
        ("address", "hostname", address), ("account", "user", account), ("port", "port", port))
        if found.get(word, [""])[0].lower() != wanted.lower()}
    if not any(os.path.realpath(whole(one, folder)) == os.path.realpath(path) for one in found.get("identityfile", [])):
        but["key"] = ""
    return but


def reworded(line, word):
    """Returns a line of settings with another first word after its keyword, and all else as it was."""
    text = line.strip()
    rest = text[WORD.match(text).end():]
    was = words(rest)[0]
    # As far as the blank after which that word is whole.
    end = next(at for at in range(1, len(rest) + 1) if rest[at:at + 1] in ("", " ", "\t") and words(rest[:at]) == [was])
    begin = line.index(text) + len(text) - len(rest)
    written = f'"{word}"' if rest.startswith('"') else quoted(word)
    return line[:begin] + written + line[begin + end:]


def renamed(folder, moves):
    """Returns the lines of the settings that name one of these files, for the new names that they get: the file, the
    number, the line and what it becomes. The names are paths from the folder, and only their last part differs. A line
    that names a link to one of them from elsewhere would lead to nothing, and is refused as "pointed". Where not all of
    the settings can be read, that is refused as "unsearched"."""
    root, changes = os.path.realpath(folder), {}
    places = {os.path.join(root, old): os.path.basename(new) for old, new in moves.items()}
    for _, path, number, word, rest in settings(folder, whole_of_it=True):
        if word not in KEY_WORDS or not words(rest):
            continue
        named = words(rest)[0]
        where, name = os.path.split(whole(named, folder))
        becomes = places.get(os.path.join(os.path.realpath(where), name))
        if becomes is None:
            if any(place in places for place in ways(os.path.join(where, name))):
                raise Refused("pointed", name=shortened(seen(named)))
            continue
        line = os.fsdecode(read(path)).split("\n")[number - 1]
        word = named[:named.rfind("/") + 1] + becomes.replace("%", "%%")
        changes[path, number] = line, reworded(line, word)
    return [(path, number, was, becomes) for (path, number), (was, becomes) in changes.items()]


def doubtful(folder, moves):
    """Returns the lines of the settings that may name one of the files that renamed() is given, where only ssh knows:
    the file, the number and the line. What ssh fills in there stands for anything."""
    found, root = [], os.path.realpath(folder)
    for _, path, number, word, rest in settings(folder):
        if word in KEY_WORDS and words(rest) and FILLED_IN.search(words(rest)[0]):
            where, name = os.path.split(pattern(words(rest)[0], folder))
            if any(fnmatch.fnmatchcase(os.path.dirname(os.path.join(base, old)), where)
                   and fnmatch.fnmatchcase(os.path.basename(old), name) for old in moves for base in (folder, root)):
                found.append((path, number, os.fsdecode(read(path)).split("\n")[number - 1].strip()))
    return found


def reword(changes):
    """Writes what renamed() returned, as far as it is not written yet. Where a file was edited since, a line counts
    wherever it stands by now."""
    files = {}
    for path, number, was, becomes in changes:
        files.setdefault(path, []).append((number - 1, was, becomes))
    for path, lines_there in files.items():
        data = content(path)
        if data is None:
            continue
        text = os.fsdecode(data).split("\n")
        for at, was, becomes in lines_there:
            if at < len(text) and text[at] in (was, becomes):
                text[at] = becomes
            else:
                text = [becomes if line == was else line for line in text]
        new = os.fsencode("\n".join(text))
        if new != data:
            write(path, new, data)
