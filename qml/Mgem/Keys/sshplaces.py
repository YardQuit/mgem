# SPDX-License-Identifier: GPL-3.0-or-later
"""What the person's own files of SSH say of where a key is used. It is read here and not by "ssh -G", as the settings
can name programs, which that would start."""
import fnmatch
import glob
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../Files"))
from authorized import is_remark, parse, signs  # noqa: E402
from keeping import Refused, read, seen, shortened  # noqa: E402

# Files of settings that are read, bytes of one, and names that are told of for one key.
MOST_FILES, MOST_SETTINGS, MOST_HOSTS = 50, 1_000_000, 20
# Computers that are listed.
MOST_COMPUTERS = 200
# How deep OpenSSH follows one file of settings into another, and files that are looked into for that.
MOST_INCLUDES, MOST_INCLUDED = 16, 1000
# The settings of the whole computer, which can name files of a person's own.
SYSTEM_SETTINGS = "/etc/ssh/ssh_config"
# The word at the beginning of a line, which can stand in quotes.
WORD = re.compile(r'"?([A-Za-z]+)"?(?:[ \t]*=[ \t]*|[ \t]+|(?="))')
# What a name for a computer, its address and an account there can be: nothing that ssh, its settings or a shell would
# take for something else.
NAME = re.compile(r"[A-Za-z0-9_][A-Za-z0-9._-]{0,99}")
ADDRESS = re.compile(r"[A-Za-z0-9_:][A-Za-z0-9._:-]{0,252}")
ACCOUNT = re.compile(r"[A-Za-z0-9_][A-Za-z0-9._@+-]{0,99}")


def whole(path, folder):
    """Returns a path in the settings as one from the root."""
    home = os.path.expanduser("~")
    return os.path.join(folder, re.sub(r"^~[^/%]*(?=/)|%d|%%|\$\{HOME\}", lambda found: "%" if found[0] == "%%"
                                       else os.path.expanduser(found[0]) if found[0][0] == "~" else home, path))


def ways(path):
    """Returns the places that a link leads through, with where it ends and without where it begins."""
    places = []
    while os.path.islink(path) and len(places) < 40:
        path = os.path.join(os.path.dirname(path), os.readlink(path))
        path = os.path.join(os.path.realpath(os.path.dirname(path)), os.path.basename(path))
        places.append(path)
    return places


def quoted(word):
    """Returns a word as it is written in the settings."""
    return f'"{word}"' if set(word) & set(" #'=\\") else word


def said(path, folder, seen_files, whole_of_it, host="*"):
    """Yields what settings() returns for one file, and for those that it names."""
    if path in seen_files:
        return
    try:
        if len(seen_files) >= MOST_FILES:
            raise Refused("untold")
        seen_files.add(path)
        found = list(lines(path))
    except Refused as refused:
        if whole_of_it:
            raise Refused("unsearched") from refused
        return
    for number, word, rest in found:
        if word in ("host", "match"):
            host = rest if word == "host" else "Match " + rest
        yield host, path, number, word, rest
        if word == "include":
            for one in words(rest):
                for file in sorted(glob.glob(pattern(one, folder))):
                    yield from said(file, folder, seen_files, whole_of_it, host)


def settings(folder, whole_of_it=False):
    """Returns what the settings in a folder say, with the files that they include: for each line the host that it is
    for, its file, its number, its first word and the rest. Files that cannot be read, or are too many or too large, are
    passed over, or refused as "unsearched" when it has to be the whole of it."""
    return list(said(os.path.join(folder, "config"), folder, set(), whole_of_it))


def lines(path):
    """Yields the number, the word and the rest of each line of a file of settings, or nothing when there is no such
    file. One that is there and cannot be read, or is too large to be, is refused as "untold": what it says is not
    known."""
    try:
        data = read(path)
    except Refused as refused:
        if os.path.isfile(path):
            raise Refused("untold") from refused
        return
    if len(data) > MOST_SETTINGS:
        raise Refused("untold")
    for number, line in enumerate(map(str.strip, os.fsdecode(data).split("\n")), 1):
        found = WORD.match(line)
        if found:
            yield number, found[1].lower(), line[found.end():]


def words(text):
    """Returns the words that follow the first one of a line of settings, cut as OpenSSH does: at blanks, with quotes,
    and a "#" at the beginning of a word ends the line. Of a line that cannot be cut, all that stands between blanks
    counts, without its quotes: too much is better here than too little."""
    found, word, quote, at = [], None, "", 0
    while at < len(text):
        letter, after = text[at], text[at + 1:at + 2]
        if letter == "\\" and (after in ("\\", '"', "'") or after == " " and not quote):
            word, at = (word or "") + after, at + 2
            continue
        if quote:
            if letter == quote:
                quote = ""
            else:
                word += letter
        elif letter in " \t":
            if word is not None:
                found.append(word)
            word = None
        elif letter == "#" and word is None:
            break
        elif letter in "\"'":
            word, quote = word or "", letter
        else:
            word = (word or "") + letter
        at += 1
    if quote:
        return text.replace('"', "").replace("'", "").split()
    return found if word is None else [*found, word]


def pattern(word, folder):
    """Returns a path or a pattern that follows "Include" as one from the root. What is only known when ssh runs stands
    for anything."""
    home = os.path.expanduser("~")
    word = re.sub(r"\$\{([^}]*)\}", lambda found: os.environ.get(found[1], "*"), word)
    word = re.sub(r"%(.)", lambda found: {"%": "%", "d": home}.get(found[1], "*"), word)
    # glob(3) takes a letter after a backslash for itself.
    word = re.sub(r"\\(.)", r"[\1]", word)
    # A class of letters, such as "[[:alpha:]]", is not known to fnmatch: any letter stands for it. ssh takes "^" in
    # brackets for itself, as fnmatch does.
    word = re.sub(r"\[!?\]?(?:\[[:=.][^]]*\]|[^]])*\]",
                  lambda found: "?" if re.search(r"\[[:=.]", found[0][1:]) else found[0], word)
    return os.path.join(folder, os.path.expanduser(word))


def includes(folder):
    """Returns the patterns of the files that are read as more settings, by those in a folder and those of the whole
    computer, as OpenSSH finds them. Where that cannot be known, it is refused as "untold"."""
    found, seen_files = [], set()
    for first, base in ((os.path.join(folder, "config"), folder), (SYSTEM_SETTINGS, os.path.dirname(SYSTEM_SETTINGS))):
        files = [first]
        for _ in range(MOST_INCLUDES + 1):
            following = []
            for file in files:
                if file in seen_files:
                    continue
                if len(seen_files) >= MOST_INCLUDED:
                    raise Refused("untold")
                seen_files.add(file)
                for _, word, rest in lines(file):
                    if word != "include":
                        continue
                    for one in words(rest):
                        found.append(pattern(one, base))
                        following += sorted(glob.glob(found[-1]))
            files = following
    return found


def settings_read(folder):
    """Returns a function that says of a path why no key is to be there, or nothing: "included" where ssh would read a
    file there as more of its settings, which stops it altogether, and "untold" in a folder below the one given, when it
    cannot be known what the settings read."""
    try:
        patterns = [os.path.split(one) for one in includes(folder)]
    except Refused as refused:
        why, below = str(refused), os.path.join(os.path.realpath(folder), "")
        return lambda path: why if os.path.realpath(os.path.dirname(path)).startswith(below) else ""

    def reads(path):
        where, name = os.path.realpath(os.path.dirname(path)), os.path.basename(path)
        found = any((last.startswith(".") or not name.startswith(".")) and fnmatch.fnmatchcase(name, last)
                    and any(os.path.realpath(one) == where for one in glob.glob(head)) for head, last in patterns)
        return "included" if found else ""

    return reads


def hosts(folder):
    """Returns the hosts that the settings in a folder have a key for, as a list for each file of a key, named by its
    real path without ".pub"."""
    used = {}
    for host, _, _, word, rest in settings(folder):
        for path in (whole(one, folder) for one in words(rest)) if word == "identityfile" else ():
            names = used.setdefault(os.path.realpath(path.removesuffix(".pub")), [])
            name = shortened(seen(host))
            if name not in names and len(names) < MOST_HOSTS:
                names.append(name)
    return used


def meant(host, name):
    """Returns whether what stands under a "Host" counts for a computer of this name. What a "Match" asks for is only
    known to ssh."""
    if host.startswith("Match "):
        return host.lower() == "match all"
    fits = [(one.startswith("!"), fnmatch.fnmatchcase(name, one.removeprefix("!").replace("[", "[[]")))
            for one in words(host)]
    return any(fit for no, fit in fits if not no) and not any(fit for no, fit in fits if no)


def computers(folder):
    """Returns the computers that the settings have a name for, each with its "name", "address", "account" and "port".
    The last two are empty where the settings do not say them. ssh itself finds out where a name leads when it is used:
    this is to choose by."""
    everything, names = settings(folder), {}
    for _, _, _, word, rest in everything:
        if word == "host":
            names.update(dict.fromkeys(filter(NAME.fullmatch, words(rest))))
    told = []
    for name in [*names][:MOST_COMPUTERS]:
        # As for ssh, what is said first counts.
        first = {}
        for host, _, _, word, rest in everything:
            if word in ("hostname", "user", "port") and word not in first and meant(host, name):
                first[word] = (words(rest) or [""])[0]
        address = re.sub("%[h%]", lambda found, name=name: name if found[0] == "%h" else "%",
                         first.get("hostname", name))
        told.append({"name": name, **{what: shortened(seen(text)) for what, text in (
            ("address", address), ("account", first.get("user", "")), ("port", first.get("port", "")))}})
    return told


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
