#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""The SSH keys of the person who uses the computer, which are the files in ~/.ssh, by ssh-keygen and ssh-add.
keeping.py says what it can be asked.

A key is always meant by its fingerprint and its file together, as one key can lie in two files. What changes a secret
part is done with a copy in memory, which takes the place of the file when it was seen to be the same key, locked with
the password that was given. Security keys and certificates are shown and left as they are."""
import base64
import contextlib
import os
import re
import stat
import sys
import time
import unicodedata
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, "../Files")]
sys.dont_write_bytecode = True
import sandbox  # noqa: E402
from keeping import (Refused, confirm, ending, plain, read, save, serve, shortened, typed,  # noqa: E402
                     vacant)
from pinentry import ask  # noqa: E402
from sshkey import (KEYGEN, MOST_KEY, SECRET, Public, aside, examined, opened, public, tool)  # noqa: E402
from sshplaces import admitted, hosts  # noqa: E402

FOLDER = os.path.expanduser("~/.ssh")
ADD = "/usr/bin/ssh-add"
# Files in the folder that are looked at, letters of a name, and names that are tried for a new file.
MOST_FILES, MOST_LABEL, MOST_TRIES = 1000, 100, 100
# Seconds in which ssh-agent has to say what it has.
AGENT_PATIENCE = 10
# What a sandbox may answer: bytes, and the words of an answer.
MOST_TOLD = 2 * MOST_KEY
TOLD = {"make": r"[A-Za-z0-9 -]{0,40}", "print": r"(SHA256:[A-Za-z0-9+/]{43})?"}
TRIES = ("", "That was not the password. Try again.", "That was not the password. This is the last try.")
# The bytes of the file that was looked at last, and what was told of it, by its id.
held = {}


def kept(path):
    """Returns the bytes of a file of the size of a key, or None."""
    try:
        data = read(path)
    except Refused:
        return None
    return data if len(data) <= MOST_KEY else None


class Pair:
    """A key in the folder: a secret part with the public one that belongs to it, or one of them alone. "name" is that
    of the file with the secret part, or of the public one when there is no other."""

    def __init__(self, name, data=None, beside=None):
        self.name, self.data, self.public, self.beside = name, data, beside, beside is not None
        self.path = os.path.join(FOLDER, name)
        self.locked, self.odd, self.mismatched = None, False, False
        if data is not None:
            try:
                found, self.locked = examined(data)
            except Refused:
                found, self.odd = None, True
            # Of the old form one learns which key it is only with its password. ssh goes by the file beside it too.
            if found and beside and found.blob != beside.blob:
                self.mismatched, self.beside = True, False
            if found and (not beside or self.mismatched):
                self.public = found
        self.about = self.public.told() if self.public else {"make": "", "print": "", "weak": False}
        if data is not None and SECRET.search(data)[1] == b"DSA":
            self.about |= {"make": "DSA", "weak": True}

    @property
    def id(self):
        """Its fingerprint and the name of its file, in letters that every program takes."""
        return self.about["print"] + "/" + urllib.parse.quote(os.fsencode(self.name), safe="")

    @property
    def secret(self):
        """Where the secret part is, as the answers tell it."""
        if self.data is not None:
            return "unread" if self.odd else "card" if self.public and self.public.hardware else "here"
        # A file that is no key, or that cannot be read.
        stem = self.path.removesuffix(".pub")
        if not self.public.certificate and os.path.lexists(stem) and not SECRET.search(kept(stem) or b""):
            return "unread"
        return "none"

    @property
    def certificate(self):
        """Whether it is a certificate, which says something of a key."""
        return bool(self.public) and self.public.certificate

    @property
    def linked(self):
        """Whether its file is a link to another place."""
        return os.path.islink(self.path)

    @property
    def exposed(self):
        """Whether others on this computer can read the secret part. ssh does not use it then."""
        try:
            return self.data is not None and bool(stat.S_IMODE(os.stat(self.path).st_mode) & 0o077)
        except OSError:
            return False

    @property
    def label(self):
        """What it is called: its comment, or the name of its file."""
        return self.public and self.public.comment or self.name

    def files(self):
        """Returns what is to be deleted with it, the secret part first."""
        return [self.path, *([self.path + ".pub"] if self.data is not None and self.beside else [])]

    def lines(self):
        """Returns the public part and that of a certificate for it, as ssh-add reads them."""
        issued = public(kept(self.path + "-cert.pub") or b"")
        return "".join(one.line + "\n" for one in (self.public, issued) if one).encode()

    def actions(self, loaded):
        """Returns what can be done with it, by whether ssh-agent has it, or None when there is none."""
        ours = self.secret == "here"
        told = typed(shortened(self.label), self.about["print"])
        possible = {
            "copy": self.public,
            "export": self.public,
            "load": ours and loaded is False and not self.exposed,
            "unload": ours and loaded,
            "remake": ours,
            "password": ours,
            "backup": ours,
            "delete": told and not self.certificate and self.secret in ("here", "none")}
        return [action for action, can in possible.items() if can]

    def described(self, loaded, places, words):
        """Returns what the answers tell of it, by whether ssh-agent has it, the hosts for each file, and the words of
        the file with the keys that may log in."""
        name = shortened(self.label)
        return {
            "kind": "ssh", "id": self.id, "name": name, "address": "", "others": [], "uses": ["login"], "begins": None,
            "secret": self.secret, "own": self.secret != "none", "fingerprint": self.about["print"],
            "make": self.about["make"], "state": "unusable" if self.secret == "unread" else "good", "trusted": False,
            "comparable": True, "typed": typed(name, self.about["print"]), "end": ending(self.about["print"]),
            "actions": self.actions(loaded), "file": shortened(self.name), "locked": self.locked, "loaded": loaded,
            "hosts": places.get(os.path.realpath(self.path.removesuffix(".pub")), []),
            "admitted": bool(self.public) and self.public.blob.encode() in words, "weak": self.about["weak"],
            "exposed": self.exposed, "linked": self.linked, "mismatched": self.mismatched,
            "certificate": self.certificate,
            # When a certificate ends is not looked at, so nothing is said of it.
            **({} if self.certificate else {"ends": None})}


def everything():
    """Returns all keys in the folder."""
    try:
        names = sorted(os.listdir(FOLDER))[:MOST_FILES]
    except FileNotFoundError:
        return []
    except OSError as error:
        raise Refused("unlisted") from error
    files = {name: data for name in names if (data := kept(os.path.join(FOLDER, name))) is not None}
    beside = {name: found for name, data in files.items() if name.endswith(".pub") and (found := public(data))}
    pairs = []
    for name, data in files.items():
        if SECRET.search(data):
            pairs.append(Pair(name, data, beside.get(name + ".pub")))
            if pairs[-1].beside:
                del beside[name + ".pub"]
    return pairs + [Pair(name, None, found) for name, found in beside.items()]


def in_agent():
    """Returns the keys that ssh-agent has, in base64, or None when there is no agent."""
    if not os.environ.get("SSH_AUTH_SOCK"):
        return None
    try:
        code, output, _ = tool(ADD, "-L", patience=AGENT_PATIENCE)
    except Refused:
        return None
    # It ends with 1 when it has none, and with 2 when it cannot be reached.
    return {words[1] for words in map(str.split, output.split("\n")) if len(words) > 1} if code in (0, 1) else None


def loaded(pair, agent):
    """Returns whether ssh-agent has a key, where "agent" is what in_agent() returned."""
    return None if agent is None or not pair.public else pair.public.blob in agent


def chosen(id, action):
    """Returns the key with an id. One that is not here, or that this cannot be done with, is refused."""
    pair = next((pair for pair in everything() if pair.id == id), None)
    if not pair:
        raise Refused("gone")
    if action not in pair.actions(loaded(pair, in_agent())):
        raise Refused("impossible")
    return pair


def twins(pair, pairs):
    """Returns the others that are the same key, with the secret part."""
    return [one for one in pairs if one.id != pair.id and one.secret == "here" and one.public and pair.public
            and one.public.blob == pair.public.blob]


def show_all():
    """Answers "list"."""
    pairs, agent, places, words = everything(), in_agent(), hosts(FOLDER), admitted(FOLDER)
    return {"keys": [{**pair.described(loaded(pair, agent), places, words),
                      "shared": [one.id for one in twins(pair, pairs)]} for pair in pairs],
            "actions": ["make", "look"]}


def unlocking(path, name, locked):
    """Returns the password of the secret key at a place, or nothing when it has none, and its Public."""
    if not locked:
        found = opened(path)
        if not found:
            raise Refused("changed")
        return b"", found
    for wrong in TRIES:
        password = ask(f"The password of the SSH key {name}", wrong)
        found = opened(path, password)
        if found:
            return password, found
    raise Refused("wrong")


def locked_with(path, password, blob):
    """Returns the bytes of a key that ssh-keygen has written. One that is another key, or that opens without this
    password, is refused."""
    found = opened(path, password)
    if opened(path) or not found or found.blob != blob:
        raise Refused("failed")
    return read(path)


def stems(kind, label):
    """Yields names for the files of a new key. ssh looks for the first one by itself."""
    first = "id_" + re.sub(r"[^a-z0-9]", "", kind.removeprefix("ssh-").split("-")[0].lower())
    letters = unicodedata.normalize("NFD", label).encode("ascii", "ignore").decode().lower()
    second = "_".join([first, *filter(None, [re.sub(r"[^a-z0-9]+", "_", letters).strip("_")[:40].strip("_")])])
    yield first
    yield second
    for number in range(2, MOST_TRIES):
        yield f"{second}_{number}"


def place(data, line, label, beside=None):
    """Saves a secret key and its public part under names that nothing has yet, and returns that of the first. "beside"
    is the name of a public part that is here already and belongs to it."""
    os.makedirs(FOLDER, mode=0o700, exist_ok=True)
    if beside:
        save(os.path.join(FOLDER, beside), data, False)
        return beside
    for name in stems(line.split(" ")[0], label):
        path = os.path.join(FOLDER, name)
        if any(os.path.lexists(path + rest) for rest in ("", ".pub", "-cert.pub")):
            continue
        save(path, data, False)
        try:
            save(path + ".pub", (line + "\n").encode(), False, secret=False)
        except Refused:
            os.unlink(path)
            raise
        return name
    raise Refused("unwritten")


def placed(name):
    """Returns the answer for a key that was made or taken in: its id."""
    return {"id": next((pair.id for pair in everything() if pair.name == name), "")}


def make(name):
    """Answers "make". The kind is Ed25519, which every SSH of the last ten years knows."""
    name = name.strip()
    if not plain(name) or len(name) > MOST_LABEL:
        raise Refused("label")
    password = ask(f"A password for the new SSH key {name}", new=True)
    with aside() as path:
        code, _, _ = tool(KEYGEN, "-q", "-t", "ed25519", "-C", name, "-f", path, passwords=(password, password))
        made = public(kept(path + ".pub") or b"")
        if code != 0 or not made:
            raise Refused("failed")
        data = locked_with(path, password, made.blob)
    return placed(place(data, Public(made.kind, made.blob, name).line, name))


def remake(id):
    """Answers "remake". The new key has the name of the old one and the day, as the two are together for a while."""
    label = re.sub(r" \d{4}-\d\d-\d\d$", "", " ".join(chosen(id, "remake").label.split()))
    return make((label if plain(label) else "SSH key")[:MOST_LABEL - 11].strip() + time.strftime(" %Y-%m-%d"))


def password(id):
    """Answers "password". A key of the old form gets the new one by it."""
    pair = chosen(id, "password")
    path = os.path.realpath(pair.path)
    with aside(pair.data) as copy:
        old, found = unlocking(copy, pair.name, pair.locked)
        new = ask(f"The new password for the SSH key {pair.name}", new=True)
        code, _, _ = tool(KEYGEN, "-q", "-p", "-f", copy, passwords=(*([old] if pair.locked else []), new, new))
        if code != 0:
            raise Refused("failed")
        data = locked_with(copy, new, found.blob)
    if kept(path) != pair.data:
        raise Refused("changed")
    save(path, data, True)
    return {}


def copy(id):
    """Answers "copy"."""
    return {"text": chosen(id, "copy").public.line}


def outwards(path, replace):
    """Refuses to write over what is in the folder with the keys, where it could be another key."""
    vacant(path, replace)
    if replace and os.path.dirname(os.path.realpath(path)) == os.path.realpath(FOLDER):
        raise Refused("unwritten")


def export(id, path, replace=False):
    """Answers "export"."""
    pair = chosen(id, "export")
    outwards(path, replace)
    save(path, (pair.public.line + "\n").encode(), replace, secret=False)
    return {}


def backup(id, path, replace=False):
    """Answers "backup". The file is as it lies here, so there has to be a password."""
    pair = chosen(id, "backup")
    outwards(path, replace)
    if not pair.locked:
        raise Refused("open")
    save(path, pair.data, replace)
    return {}


def load(id):
    """Answers "load"."""
    pair = chosen(id, "load")
    with aside(pair.data) as path:
        word, found = unlocking(path, pair.name, pair.locked)
    code, _, _ = tool(ADD, "-q", pair.path, passwords=[word] if pair.locked else [])
    if code != 0 or found.blob not in (in_agent() or ()):
        raise Refused("failed")
    return {}


def unloaded(pair):
    """Takes a key from ssh-agent, and returns whether it is gone from there."""
    if loaded(pair, in_agent()):
        tool(ADD, "-q", "-d", "-", given=pair.lines())
    return not loaded(pair, in_agent())


def unload(id):
    """Answers "unload"."""
    if not unloaded(chosen(id, "unload")):
        raise Refused("failed")
    return {}


def look(path):
    """Answers "look". The file is read in a sandbox, where nothing else is."""
    held.clear()
    data = read(path)
    if len(data) > MOST_KEY:
        raise Refused("large")
    beside = {name: os.path.join(HERE, name) for name in ("keeping.py", "askpass.sh")}
    try:
        told = sandbox.Sandbox(None, os.path.join(HERE, "sshkey.py"), beside=beside, named=True).told(
            {"data": base64.b64encode(data).decode()}, MOST_TOLD, sandbox.PATIENCE)
    except sandbox.Refused as refused:
        raise Refused("unread") from refused
    if told.get("problem") in ("public", "keyless"):
        raise Refused(told["problem"])
    line = told.get("line")
    found = public(line.encode(errors="replace")) if isinstance(line, str) else None
    if line != "" and not found or not isinstance(told.get("locked"), bool) or not isinstance(told.get("weak"), bool) \
            or not all(isinstance(told.get(what), str) and re.fullmatch(form, told[what])
                       for what, form in TOLD.items()):
        raise Refused("unread")
    if found and found.hardware:
        raise Refused("hardware")
    name = found and found.comment or os.path.basename(path)
    id = told["print"] + "/"
    held[id] = data, found, told["locked"], name
    return {"keys": [{
        "kind": "ssh", "id": id, "name": shortened(name), "address": "", "others": [], "uses": ["login"],
        "ends": None, "secret": "none", "own": False, "fingerprint": told["print"], "make": told["make"],
        "state": "good", "trusted": False, "comparable": True, "weak": told["weak"], "locked": told["locked"],
        "known": bool(found) and any(pair.public and pair.public.blob == found.blob for pair in everything()),
        "private": True, "changes": None}]}


def take(ids):
    """Answers "import". A key with a password is taken in only when that is known, as it would be of no use."""
    if len(ids) != 1 or ids[0] not in held:
        raise Refused("gone")
    data, found, locked, name = held[ids[0]]

    def here(key):
        """Returns the public part that is here without the secret one, and refuses a key that is here whole."""
        same = [pair for pair in everything() if pair.public and pair.public.blob == key.blob]
        if any(pair.data is not None for pair in same):
            raise Refused("present")
        return next((stem for pair in same if not os.path.lexists(os.path.join(
            FOLDER, stem := pair.name.removesuffix(".pub")))), None)

    if found:
        here(found)
    with aside(data) as path:
        _, whole = unlocking(path, name, locked)
    if found and found.blob != whole.blob:
        raise Refused("unread")
    beside = here(whole)
    whole.comment = whole.comment or (found.comment if found else "")
    stem = place(data, whole.line, whole.comment or name, beside)
    held.clear()
    return {"left": 0, **placed(stem)}


def delete(id, typed):
    """Answers "delete". "stays" says whether the secret part is still somewhere: where a link has led, or with
    ssh-agent."""
    pair = chosen(id, "delete")
    pairs = everything()
    confirm(pair.described(None, {}, ()), typed)
    stays = pair.linked
    # What another file has too is still wanted there.
    if pair.data is not None and not pair.linked and not twins(pair, pairs):
        with contextlib.suppress(Refused):
            stays = not unloaded(pair)
    first, *others = pair.files()
    try:
        os.unlink(first)
    except OSError as error:
        raise Refused("kept" if pair.data is not None else "failed") from error
    try:
        for path in others:
            os.unlink(path)
    except OSError as error:
        raise Refused("remains") from error
    return {"stays": stays}


if __name__ == "__main__":
    serve({"list": show_all, "make": make, "remake": remake, "password": password, "copy": copy, "export": export,
           "backup": backup, "load": load, "unload": unload, "look": look, "import": take, "delete": delete})
