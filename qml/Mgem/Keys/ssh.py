#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""The SSH keys of the person who uses the computer, which are the files in ~/.ssh and in the folders below it, by
ssh-keygen and ssh-add. keeping.py says what it can be asked. A file is named by its path from ~/.ssh.

A key is always meant by its fingerprint and its file together, as one key can lie in two files. Which key a secret
part is comes from that file alone. One that does not say so before it is opened is told of without a fingerprint, and
the public file beside it by itself. What changes a secret part is done with a copy in memory, which takes the place of
the file when it was seen to be the same key, locked with the password that was given. A file with more than one key is
not changed. Security keys and certificates are shown and left as they are. A public file whose secret part is here
is told with that key, not as one of its own."""
import base64
import contextlib
import fcntl
import hashlib
import json
import os
import pwd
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
import sshrename  # noqa: E402
from keeping import (LONG_PATIENCE, SSH_FOLDER as FOLDER, WRITTEN, Refused, clear, confirm, ending,  # noqa: E402
                     held_folder, memory, plain, read, rewrite, run, save, seen, serve, shortened, typed, vacant,
                     workplace)
from pinentry import ask  # noqa: E402
from sshkey import KEYGEN, MOST_KEY, SECRET, Public, examined, lent, opened, public, tool  # noqa: E402
from sshplaces import (ACCOUNT, ADDRESS, NAME, admitted, computers, hosts, quoted, settings,  # noqa: E402
                       settings_read, ways)
from sshrename import unfit  # noqa: E402
from sshsettings import BEGINNING, INCLUDE, OURS, doubtful, in_the_way, renamed, use_for  # noqa: E402

ADD = "/usr/bin/ssh-add"
# Files that are looked at, how deep in folders below ~/.ssh, letters of a name, and names that are tried for a new
# file.
MOST_FILES, MOST_DEPTH, MOST_LABEL, MOST_TRIES = 1000, 3, 100, 100
# Folders that are offered for a new key.
MOST_OFFERED = 8
# The files that ssh tries without being told of them.
USUAL = {"id_" + kind for kind in ("rsa", "ecdsa", "ecdsa_sk", "ed25519", "ed25519_sk", "xmss", "dsa")}
# Seconds in which ssh-agent has to say what it has.
AGENT_PATIENCE = 10
# What a sandbox may answer: bytes, and the words of an answer.
MOST_TOLD = 2 * MOST_KEY
TOLD = {"make": r"[A-Za-z0-9 -]{0,40}", "print": r"(SHA256:[A-Za-z0-9+/]{43})?"}
TRIES = ("", "That was not the password. Try again.", "That was not the password. This is the last try.")
# A file that a key was written to before it got its name, and how old it is when nothing writes it any more.
LEFTOVER, LEFT_AFTER = re.compile(re.escape(WRITTEN) + r"[a-z0-9_]{8}"), 60
# How the text of a key begins, a secret or a public one, and bytes of a file that are compared with such a beginning.
KEY_BEGINS, MOST_BEGINNING = (b"-----BEGIN", b"ssh-", b"ecdsa-", b"sk-"), 16
# What is done to a file as a whole, so that all else in it would be lost or kept without a word.
WHOLE = ("password", "backup", "delete")
# The bytes of the file that was looked at last, and what was told of it, by its id.
held = {}
# What was found out, so that a list that is read again looks only at what has changed: the files that have no key, by
# their path, with what tells a changed one; what a secret key shows, by the hash of its file; and how a public one is
# told of.
keyless, shows, makes = {}, {}, {}


def stamp(path):
    """Returns what tells whether a file has changed, or None for what is no file of the size of a key."""
    try:
        facts = os.stat(path)
    except OSError:
        return None
    if not stat.S_ISREG(facts.st_mode) or facts.st_size > MOST_KEY:
        return None
    return facts.st_dev, facts.st_ino, facts.st_size, facts.st_ctime_ns


def kept(path):
    """Returns the bytes of a file of the size of a key, or None. A larger one is not read."""
    if not stamp(path):
        return None
    try:
        data = read(path)
    except Refused:
        return None
    return data if len(data) <= MOST_KEY else None


def examined_once(data):
    """Returns what examined() tells of the bytes of a secret key, which is asked once for the same bytes."""
    mark = hashlib.sha256(data).digest()
    # A refusal is not kept, as ssh-keygen can fail for a while.
    if mark not in shows:
        shows[mark] = examined(data)
    found, locked, alone = shows[mark]
    # A comment can be given to it afterwards.
    return found and Public(found.kind, found.blob, found.comment), locked, alone


def told_once(key):
    """Returns Public.told() of a key, which is asked once for the same key."""
    if (key.kind, key.blob) not in makes:
        told = key.told()
        if not told["print"]:
            return told
        makes[key.kind, key.blob] = told
    return dict(makes[key.kind, key.blob])


def single(text):
    """Returns whether a public file has one line and no more."""
    return len(text.strip().splitlines()) == 1


class Pair:
    """A key in the folder: a secret part with the public one that is proved to belong to it, or one of them alone.
    "name" is that of the file with the secret part, or of the public one when there is no other. "files" are the bytes
    of all files there. For a public part "stem" is the Pair of the secret file that it lies beside, if there is one.
    "also" are the names of other files that have the public part of a secret one."""

    def __init__(self, name, files, stem=None):
        self.name, self.path, self.stem = name, os.path.join(FOLDER, name), stem
        self.data = files[name] if SECRET.search(files[name]) else None
        self.locked, self.odd, self.alone, self.mismatched, self.also = None, False, True, False, []
        # What is to be deleted with it, the secret part first, by name.
        self.files = {name: files[name]}
        if self.data is None:
            self.public, self.alone = public(files[name]), single(files[name])
        else:
            self.read(files.get(name + ".pub"))
        self.about = told_once(self.public) if self.public else {"make": "", "print": "", "weak": False}
        if self.data is not None and SECRET.search(self.data)[1] == b"DSA":
            self.about |= {"make": "DSA", "weak": True}

    def read(self, text):
        """Finds out which key the secret part is, and whether a public file with this text is that of the same."""
        self.public = None
        try:
            self.public, self.locked, self.alone = examined_once(self.data)
        except Refused:
            self.odd = True
        beside = public(text) if text else None
        if not self.public or not beside:
            return
        if beside.blob != self.public.blob:
            self.mismatched = True
            return
        self.public = beside
        # Of a link only that is deleted, and what else is in a file stays.
        if not self.linked and single(text):
            self.files[self.name + ".pub"] = text

    @property
    def id(self):
        """Its fingerprint and the name of its file, in letters that every program takes. Without a fingerprint what the
        file holds stands in its place."""
        mark = self.about["print"] or hashlib.sha256(self.files[self.name]).hexdigest()
        return mark + "/" + urllib.parse.quote(os.fsencode(self.name), safe="")

    @property
    def secret(self):
        """Where the secret part is, as the answers tell it."""
        if self.data is not None:
            return "unread" if self.odd else "card" if self.public and self.public.hardware else "here"
        if self.public.certificate:
            return "none"
        if self.stem and self.stem.data is not None:
            return "unread" if self.stem.odd else "none" if self.stem.public else "unsure"
        # A file that is no key, or that cannot be read.
        return "unread" if os.path.lexists(self.path.removesuffix(".pub")) else "none"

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

    def lines(self):
        """Returns the public part and that of a certificate for it, as ssh-add reads them."""
        issued = public(kept(self.path.removesuffix(".pub") + "-cert.pub") or b"")
        if issued and not (issued.certificate and issued.told()["print"] == self.about["print"]):
            issued = None
        return "".join(one.line + "\n" for one in (self.public, issued) if one).encode()

    def actions(self, agent):
        """Returns what can be done with it. "agent" is the Agent, or None when it was not asked."""
        ours = self.secret == "here"
        told = typed(shortened(self.label), self.about["print"])
        possible = {
            "close": self.exposed,
            # ssh takes the public file beside a key for its own, and no key that others can read.
            "put": ours and self.public and not self.exposed and not self.mismatched and self.named,
            "use": ours and self.named,
            "rename": ours,
            "copy": self.public,
            "export": self.public,
            "load": ours and agent and agent.keys is not None and not agent.has(self) and not self.exposed,
            "unload": agent and agent.has(self) and not agent.keeps and not self.certificate
            and self.secret != "card",
            "password": ours,
            "remake": ours,
            "backup": ours,
            "delete": told and not self.certificate and self.secret in ("here", "none", "unsure")}
        return [action for action, can in possible.items() if can and (self.alone or action not in WHOLE)]

    def setting(self, agent, places):
        """Returns the line that the settings of SSH need for ssh to find the secret part, or nothing when it does so
        by itself, has been told, or ssh-agent has the key."""
        if self.secret not in ("here", "card") or self.name in USUAL or os.path.realpath(self.path) in places \
                or agent and agent.has(self) or not self.named:
            return ""
        return "IdentityFile " + self.named

    @property
    def named(self):
        """Its file as the settings of SSH name it, or nothing when they cannot."""
        # A sign of percent stands for itself only when doubled, and no path can have a quote. ssh fills in "${...}",
        # and takes a backslash for more than itself.
        name = self.name.replace("%", "%%")
        if '"' in name or "\\" in name or "${" in name or name != seen(name):
            return ""
        return quoted("~/.ssh/" + name)

    def described(self, agent=None, places=None, may=()):
        """Returns what the answers tell of it, by the Agent, the hosts for each file, and the keys that may log in."""
        name = shortened(self.label)
        return {
            "kind": "ssh", "id": self.id, "name": name, "address": "", "others": [], "uses": ["login"], "begins": None,
            "secret": self.secret, "own": self.data is not None or self.secret == "unread",
            "fingerprint": self.about["print"], "make": self.about["make"],
            "state": "unusable" if self.secret == "unread" else "good", "trusted": False, "comparable": True,
            "typed": typed(name, self.about["print"]), "end": ending(self.about["print"]),
            "actions": self.actions(agent), "file": shortened(self.name), "locked": self.locked,
            "loaded": agent.has(self) if agent else None,
            "hosts": (places or {}).get(os.path.realpath(self.path.removesuffix(".pub")), []),
            "also": [shortened(name) for name in self.also],
            "setting": "" if places is None else self.setting(agent, places),
            "admitted": bool(self.public) and self.public.blob in may, "weak": self.about["weak"],
            "exposed": self.exposed, "linked": self.linked, "mismatched": self.mismatched, "crowded": not self.alone,
            "certificate": self.certificate,
            # When a certificate ends is not looked at, so nothing is said of it.
            **({} if self.certificate else {"ends": None})}


def names():
    """Returns the names of the files in the folder and in those below it, the nearest first."""
    return tree()[0]


def unwelcome():
    """Returns a function that says why a new key cannot have a name in ~/.ssh, by what the settings of SSH read of it
    or of its public part, or nothing. settings_read() has the reasons."""
    reads = settings_read(FOLDER)

    def why(name):
        path = os.path.join(FOLDER, name)
        return reads(path) or reads(path + ".pub")

    return why


def shut():
    """Returns why no folder below ~/.ssh takes a key at all, or nothing."""
    why = settings_read(FOLDER)(os.path.join(FOLDER, "any", "key"))
    return why if why == "untold" else ""


def offered(keep=""):
    """Returns the names of the folders that a key is offered to go to, "" for ~/.ssh: a few, those with keys first,
    none that the settings read, and "keep", which is proposed."""
    with_keys, read_as_settings = {os.path.dirname(pair.name) for pair in everything()}, unwelcome()
    # A folder is read as a whole when a key of the usual name in it would be.
    open_ones = [folder for folder in tree()[1] if not read_as_settings(os.path.join(folder, "id_ed25519"))]
    order = lambda folder: (folder != "", folder not in with_keys, folder)
    few = sorted(open_ones, key=lambda folder: (folder != keep, *order(folder)))[:MOST_OFFERED]
    return sorted(few, key=order)


def tree():
    """Returns the names of the files and of the folders in ~/.ssh, at most as deep as keys are looked for. No link to
    a folder is followed, so that each file is met once and none outside."""
    found, folders = [], [""]
    for folder in folders:
        try:
            with os.scandir(os.path.join(FOLDER, folder)) as entries:
                for entry in sorted(entries, key=lambda entry: entry.name):
                    name = os.path.join(folder, entry.name)
                    if not entry.is_dir(follow_symlinks=False):
                        found.append(name)
                    # What is hidden, such as that of git, is neither searched nor offered.
                    elif not entry.name.startswith(".") and name.count("/") < MOST_DEPTH and len(folders) < MOST_FILES:
                        folders.append(name)
        except OSError as error:
            if not folder and not isinstance(error, FileNotFoundError):
                raise Refused("unlisted") from error
        if len(found) >= MOST_FILES:
            break
    return found[:MOST_FILES], folders


def key_files():
    """Returns the bytes of each file with a secret or a public key, by name."""
    files = {}
    for name in names():
        path = os.path.join(FOLDER, name)
        facts = stamp(path)
        if not facts or keyless.get(path) == facts:
            continue
        data = kept(path)
        if data is None:
            continue
        if SECRET.search(data) or public(data):
            files[name] = data
        else:
            keyless[path] = facts
    return files


def everything():
    """Returns all keys in the folder."""
    files = key_files()
    pairs = {name: Pair(name, files) for name, data in files.items() if SECRET.search(data)}
    proved = {name + ".pub" for name, pair in pairs.items()
              if name + ".pub" in files and pair.public and not pair.mismatched}
    secrets = {}
    for pair in pairs.values():
        if pair.public:
            secrets.setdefault(pair.public.blob, []).append(pair)
    others = []
    for name, data in files.items():
        if not name.endswith(".pub") or name in pairs or name in proved or not public(data):
            continue
        one = Pair(name, files, pairs.get(name.removesuffix(".pub")))
        # A file with more lines than one has more than this key in it.
        whole = secrets.get(one.public.blob) if one.alone else None
        for pair in whole or ():
            pair.also.append(name)
            # A locked key without its public file beside it does not tell its name.
            pair.public.comment = pair.public.comment or one.public.comment
        if not whole:
            others.append(one)
    return [*pairs.values(), *others]


def reached(name):
    """Returns whether the folder of a file is still the one in which it was found, with no link on the way."""
    folder = os.path.dirname(name)
    return os.path.realpath(os.path.join(FOLDER, folder)) == os.path.normpath(os.path.join(os.path.realpath(FOLDER),
                                                                                           folder))


class Agent:
    """What ssh-agent has now: whether it is "there"; its "keys", in base64, or None when it does not say; and whether
    it "keeps" them, as that of gpg does, which does not take one out when it is asked to."""

    def __init__(self):
        self.there, self.keys, self.keeps = bool(os.environ.get("SSH_AUTH_SOCK")), None, False
        if not self.there:
            return
        try:
            code, output, said = tool(ADD, "-L", patience=AGENT_PATIENCE)
        except Refused:
            return
        if code == 2 and re.search("No such file|refused", said):
            self.there = False
        elif code == 0 or "has no identities" in output:
            self.keys = {words[1] for words in map(str.split, output.split("\n")) if len(words) > 1
                         and words[1].startswith("AAAA")}
            place = run(["/usr/bin/gpgconf", "--list-dirs", "agent-ssh-socket"])[1].strip()
            self.keeps = os.path.realpath(place) == os.path.realpath(os.fsencode(os.environ["SSH_AUTH_SOCK"]))

    def has(self, pair):
        """Returns whether it has a key, or None when that cannot be told."""
        return None if self.keys is None or not pair.public else pair.public.blob in self.keys


def chosen(id, action):
    """Returns the key with an id. One that is not here, or that this cannot be done with, is refused."""
    pair = next((pair for pair in everything() if pair.id == id), None)
    if not pair:
        raise Refused("gone")
    if not pair.alone and action in WHOLE:
        raise Refused("crowded")
    if action not in pair.actions(Agent() if action in ("load", "unload") else None):
        raise Refused("impossible")
    return pair


def twins(pair, pairs):
    """Returns the others that are the same key, with a secret part of their own. A link to the file of this one, or the
    file that this one leads to, is no other."""
    return [one for one in pairs if one.secret == "here" and one.public and pair.public
            and one.public.blob == pair.public.blob and os.path.realpath(one.path) != os.path.realpath(pair.path)]


def show_all():
    """Answers "list". "unfinished" says why a new name that was begun for a key is not finished, as finish() does."""
    unfinished = sshrename.settle()
    pairs, agent, places, may = everything(), Agent(), hosts(FOLDER), admitted(FOLDER)
    root = os.path.realpath(FOLDER)
    led = {pair.name: ways(pair.path) for pair in pairs if pair.linked}
    return {"keys": [{**pair.described(agent, places, may), "shared": [one.id for one in twins(pair, pairs)],
                      "links": [shortened(name) for name, way in led.items() if os.path.join(root, pair.name) in way]}
                     for pair in pairs],
            "actions": ["admit", "make", "look"], "open": bool(open_to_others()), "unfinished": unfinished}


def unlocking(data, name, locked):
    """Returns the password of the secret key in some bytes, or nothing when it has none, and its Public."""
    if not locked:
        found = opened(data)
        if not found:
            raise Refused("changed")
        return b"", found
    for wrong in TRIES:
        password = ask(f"The password of the SSH key {name}", wrong)
        found = opened(data, password)
        if found:
            return password, found
    raise Refused("wrong")


def locked_with(data, password, blob):
    """Returns the bytes of a key that ssh-keygen has written. One that is another key, or that opens without this
    password, is refused."""
    found = opened(data, password)
    if opened(data) or not found or found.blob != blob:
        raise Refused("failed")
    return data


def stems(kind, label):
    """Yields names for the files of a new key. ssh looks for the first one by itself."""
    first = "id_" + re.sub(r"[^a-z0-9]", "", kind.removeprefix("ssh-").split("-")[0].lower())
    letters = unicodedata.normalize("NFD", label).encode("ascii", "ignore").decode().lower()
    second = "_".join([first, *filter(None, [re.sub(r"[^a-z0-9]+", "_", letters).strip("_")[:40].strip("_")])])
    yield first
    yield second
    for number in range(2, MOST_TRIES):
        yield f"{second}_{number}"


def taken(name):
    """Returns whether a file for a key cannot get a name, as one has it or what belongs to it."""
    return any(os.path.lexists(os.path.join(FOLDER, name) + rest) for rest in ("", ".pub", "-cert.pub"))


def free_name(kind, label, folder=""):
    """Returns the name that a new file for a key gets, in a folder below ~/.ssh or in that one."""
    read_as_settings, held_back = unwelcome(), ""
    for stem in stems(kind, label):
        name = os.path.join(folder, stem)
        if why := read_as_settings(name):
            held_back = why
        elif not taken(name):
            return name
    raise Refused(held_back or "unwritten")


def chosen_name(folder, file):
    """Returns the name in ~/.ssh for a new key, from a folder and a file's name that somebody chose."""
    if folder not in tree()[1]:
        raise Refused("nofolder")
    name = os.path.join(folder, file)
    if problem := unfit(file):
        raise Refused(problem)
    if why := unwelcome()(name):
        raise Refused(why)
    if taken(name):
        raise Refused("inuse")
    return name


def secret_here(data, key, pairs):
    """Returns the Pair that has a secret key already, by its bytes or by its public part, or None."""
    return next((pair for pair in pairs if pair.data is not None
                 and (pair.data == data or key and pair.public and pair.public.blob == key.blob)), None)


def lone(key, pairs):
    """Returns the name that the secret part of a public one here gets beside it, or None."""
    stems = [pair.name.removesuffix(".pub") for pair in pairs if pair.public and pair.public.blob == key.blob]
    read_as_settings = unwelcome()
    return next((stem for stem in stems if not unfit(os.path.basename(stem)) and not read_as_settings(stem)
                 and not os.path.lexists(os.path.join(FOLDER, stem))), None)


def place(data, line, label, beside=None, folder="", name=""):
    """Saves a secret key and its public part under names that nothing has yet, and returns that of the first. "beside"
    is the name of a public part that is here already and belongs to it, "folder" one below ~/.ssh, and "name" one that
    chosen_name() gave."""
    os.makedirs(FOLDER, mode=0o700, exist_ok=True)
    name = beside or name or free_name(line.split(" ")[0], label, folder)
    with held_folder(os.path.dirname(name)) as at:
        path = os.path.join(at, os.path.basename(name))
        save(path, data, False)
        if not beside:
            try:
                save(path + ".pub", (line + "\n").encode(), False, secret=False)
            except Refused:
                os.unlink(path)
                raise
    return name


def placed(name):
    """Returns the answer for a key that was made or taken in: its id."""
    return {"id": next((pair.id for pair in everything() if pair.name == name), "")}


def propose(label):
    """Answers "propose": the name that a new key would get, and the folders that it can go to."""
    folders = offered()
    return {"name": free_name("ssh-ed25519", label.strip(), folders[0] if folders else ""), "folders": folders,
            "shut": shut()}


def make(name, file="", folder=""):
    """Answers "make"."""
    return made_in(folder, name, file)


def made_in(folder_of_it, name, file=""):
    """Makes a key in a folder below ~/.ssh, or in that one, and returns the answer. The kind is Ed25519, which every
    SSH of the last ten years knows."""
    name = name.strip()
    if not plain(name) or len(name) > MOST_LABEL:
        raise Refused("label")
    # A place or a name that will not do is told of before a password is asked for.
    if file:
        file = chosen_name(folder_of_it, file)
    else:
        free_name("ssh-ed25519", name, folder_of_it)
    password = ask(f"A password for the new SSH key {name}", new=True)
    with workplace() as folder:
        path = os.path.join(folder, "key")
        code, _, _ = tool(KEYGEN, "-q", "-t", "ed25519", "-C", name, "-f", path, passwords=(password, password))
        made = public(kept(path + ".pub") or b"")
        if code != 0 or not made:
            raise Refused("failed")
        data = locked_with(kept(path) or b"", password, made.blob)
    return placed(place(data, Public(made.kind, made.blob, name).line, name, folder=folder_of_it, name=file))


def remake(id):
    """Answers "remake". The new key has the name of the old one and the day, and lies beside it, as the two are
    together for a while."""
    old = chosen(id, "remake")
    label = re.sub(r" \d{4}-\d\d-\d\d$", "", " ".join(old.label.split()))
    name = (label if plain(label) else "SSH key")[:MOST_LABEL - 11].strip()
    return made_in(os.path.dirname(old.name), name + time.strftime(" %Y-%m-%d"))


def password(id):
    """Answers "password". A key of the old form gets the new one by it."""
    pair = chosen(id, "password")
    path = os.path.realpath(pair.path)
    old, found = unlocking(pair.data, pair.name, pair.locked)
    new = ask(f"The new password for the SSH key {pair.name}", new=True)
    with lent(pair.data) as (copy, files):
        code, _, _ = tool(KEYGEN, "-q", "-p", "-f", copy, files=files,
                          passwords=(*([old] if pair.locked else []), new, new))
        written = kept(copy)
    if code != 0 or not written:
        raise Refused("failed")
    data = locked_with(written, new, found.blob)
    # rewrite() compares the bytes.
    if not reached(pair.name) or os.path.realpath(pair.path) != path:
        raise Refused("changed")
    rewrite(path, data, pair.data)
    return {}


def copy(id):
    """Answers "copy"."""
    return {"text": chosen(id, "copy").public.line}


def export(id, path, replace=False):
    """Answers "export"."""
    pair = chosen(id, "export")
    vacant(path, replace)
    save(path, (pair.public.line + "\n").encode(), replace, secret=False)
    return {}


def backup(id, path, replace=False):
    """Answers "backup". The file is as it lies here, so there has to be a password."""
    pair = chosen(id, "backup")
    vacant(path, replace)
    if not pair.locked:
        raise Refused("open")
    save(path, pair.data, replace)
    return {}


def load(id):
    """Answers "load"."""
    pair = chosen(id, "load")
    word, found = unlocking(pair.data, pair.name, pair.locked)
    # The agent of gpg asks for a password of its own meanwhile.
    code, _, _ = tool(ADD, "-q", pair.path, passwords=[word] if pair.locked else [], patience=LONG_PATIENCE)
    if code != 0 or found.blob not in (Agent().keys or ()):
        raise Refused("failed")
    return {}


def unloaded(pair):
    """Takes a key from ssh-agent. Returns nothing when it is not there any more, "agent" when it is, and "unsure" when
    that cannot be told. An agent that is locked says that it has no keys, and nothing tells that from an empty one."""
    agent = Agent()
    if agent.has(pair) and not agent.keeps:
        code, _, _ = tool(ADD, "-q", "-d", "-", given=pair.lines(), patience=AGENT_PATIENCE)
        agent = Agent()
        # It was locked meanwhile.
        if code != 0 and agent.keys == set():
            return "unsure"
    if not agent.there or agent.keys == set():
        return ""
    return {True: "agent", False: "", None: "unsure"}[agent.has(pair)]


def unload(id):
    """Answers "unload"."""
    if unloaded(chosen(id, "unload")):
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
    if told.get("problem") in ("public", "keyless", "crowded"):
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
    pairs = everything()
    there = secret_here(data, found, pairs)
    copy, folders = "", offered()
    if found and not there:
        copy = lone(found, pairs) or free_name(found.kind, name, folders[0] if folders else "")
        # The folder of the proposed name has to be among those offered.
        folders = offered(os.path.dirname(copy))
    return {"keys": [{
        "kind": "ssh", "id": id, "name": shortened(name), "address": "", "others": [], "uses": ["login"],
        "ends": None, "secret": "none", "own": False, "fingerprint": told["print"], "make": told["make"],
        "state": "good", "trusted": False, "comparable": True, "weak": told["weak"], "locked": told["locked"],
        "known": bool(found) and any(pair.public and pair.public.blob == found.blob for pair in pairs),
        "here": shortened(there.name) if there else "", "copy": copy, "folders": folders, "shut": shut(),
        "private": True, "changes": None}]}


def take(ids, file="", folder=None):
    """Answers "import". A key with a password is taken in only when that is known, as it would be of no use."""
    if len(ids) != 1 or ids[0] not in held:
        raise Refused("gone")
    data, found, locked, name = held[ids[0]]

    def here(key):
        """Refuses a key that is here, and returns the name that it gets beside its public part, if that is here."""
        pairs = everything()
        there = secret_here(data, key, pairs)
        if there:
            raise Refused("present", name=shortened(there.name))
        return lone(key, pairs)

    def wanted(beside):
        """Returns the name that was chosen, or nothing when it is that of the public part or none was chosen."""
        if not file or os.path.join(folder, file) == beside:
            return ""
        return chosen_name(folder or "", file)

    # Without a name this is all that keeps the folder to ~/.ssh.
    if folder is not None and folder not in tree()[1]:
        raise Refused("nofolder")
    # A name that will not do is told of before a password is asked for.
    wanted(here(found) if found else None)
    _, whole = unlocking(data, name, locked)
    if found and found.blob != whole.blob:
        raise Refused("unread")
    beside = here(whole)
    new = wanted(beside)
    # Where a name or a folder was chosen, that of a public part counts only when it is the same.
    if new or folder is not None and beside and os.path.join(folder, file or os.path.basename(beside)) != beside:
        beside = None
    whole.comment = whole.comment or (found.comment if found else "")
    stem = place(data, whole.line, whole.comment or name, beside, folder or "", new)
    held.clear()
    return {"left": 0, "locked": locked, **placed(stem)}


def delete(id, typed):
    """Answers "delete". "stays" says where the secret part still is: nothing, "link" for where a link has led, "agent"
    for ssh-agent, and "unsure" when that does not say."""
    pair = chosen(id, "delete")
    confirm(pair.described(), typed)
    stays = ""
    if pair.linked:
        stays = "link"
    # What another file has too is still wanted there.
    elif pair.data is not None and not twins(pair, everything()):
        try:
            stays = unloaded(pair)
        except Refused:
            stays = "unsure"
    # The agent can have taken its time.
    if any(not reached(name) or kept(os.path.join(FOLDER, name)) != data for name, data in pair.files.items()):
        raise Refused("changed")
    first, *others = (os.path.join(FOLDER, name) for name in pair.files)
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


def me():
    """Returns the name of the person's account."""
    return pwd.getpwuid(os.getuid()).pw_name


def show_computers():
    """Answers "computers"."""
    return {"computers": computers(FOLDER), "account": me()}


def aim(id="", name="", address="", account="", port="", prompt=""):
    """Answers "aim", for a key, or for the prompt of Bash, which is to be "put" there or to "remove". What was typed is
    looked at here, and in ssh as well."""
    if prompt:
        what = {"prompt": prompt}
    else:
        pair = chosen(id, "put")
        what = {"key": pair.path, "line": pair.public.line, "print": pair.about["print"],
                "label": shortened(pair.label)}
    # mgem-put-key works there.
    memory()
    if name:
        if not any(one["name"] == name for one in computers(FOLDER)):
            raise Refused("unnamed")
        account = port = ""
    else:
        account, port = checked(address, account, port or "22")
    return {"aim": {**what, "name": name or address, "host": name or address, "account": account, "port": port}}


def checked(address, account, port):
    """Returns the account and the port, once these are seen to be an address, an account and a port."""
    if re.fullmatch("[^:]+:[0-9]+", address):
        raise Refused("ported")
    if not ADDRESS.fullmatch(address):
        raise Refused("computer")
    if not ACCOUNT.fullmatch(account):
        raise Refused("account")
    if not re.fullmatch("[0-9]{1,5}", port) or not 0 < int(port) < 65536:
        raise Refused("port")
    return account, str(int(port))


def use(id, name, address, account, port="", agreed=False):
    """Answers "use", with what ssh does otherwise after all, as "but"."""
    pair = chosen(id, "use")
    if not NAME.fullmatch(name):
        raise Refused("hostname")
    account, port = checked(address, account, port or "22")
    use_for(FOLDER, name, address, account, port, pair.named, agreed)
    return {"but": in_the_way(FOLDER, name, address, account, port, pair.path)}


def intended(id, file):
    """Returns the Pair, the new name of each of its files by the old one, and the lines of the settings that change, as
    renamed() has them, for a new name of its file."""
    pair = chosen(id, "rename")
    name = chosen_name(os.path.dirname(pair.name), file)
    # A public file that belongs to another key keeps its name. Any other goes along, also a link.
    beside = [end for end in sshrename.BESIDE if end != ".pub" or not pair.mismatched]
    moves = {pair.name + end: name + end for end in ("", *beside)
             if os.path.lexists(os.path.join(FOLDER, pair.name + end))}
    places = {os.path.join(os.path.realpath(FOLDER), old) for old in moves}
    for link in names():
        if places.intersection(ways(os.path.join(FOLDER, link))):
            raise Refused("pointed", name=shortened(seen(link)))
    return pair, moves, renamed(FOLDER, moves)


def marked(moves, changes):
    """Returns what tells whether a new name still changes the same."""
    return hashlib.sha256(json.dumps([moves, changes]).encode()).hexdigest()


def renaming(id, file):
    """Answers "renaming"."""
    pair, moves, changes = intended(id, file)
    alike = {}
    for path, number, was, becomes in changes:
        alike.setdefault((path, was.strip(), becomes.strip()), []).append(number)
    shown = lambda path: shortened(seen(re.sub("^" + re.escape(os.path.expanduser("~/")), "~/", path)))
    return {"moves": [[shortened(seen(one)) for one in move] for move in moves.items()], "mark": marked(moves, changes),
            "lines": [{"file": shown(path), "numbers": numbers, "was": shortened(seen(was)),
                       "becomes": shortened(seen(becomes))} for (path, was, becomes), numbers in alike.items()],
            "doubtful": [{"file": shown(path), "number": number, "line": shortened(seen(line))}
                         for path, number, line in doubtful(FOLDER, moves)],
            "usual": pair.name in USUAL and moves[pair.name] not in USUAL}


def rename(id, file, mark):
    """Answers "rename"."""
    with sshrename.alone():
        if why := sshrename.finish():
            raise Refused(why)
        pair, moves, changes = intended(id, file)
        if marked(moves, changes) != mark:
            raise Refused("resettled")
        sshrename.rename(moves, changes)
    return placed(moves[pair.name])


def close(id):
    """Answers "close"."""
    os.chmod(chosen(id, "close").path, 0o600)
    return {}


def open_to_others():
    """Returns the folders and files in ~/.ssh by which others here could decide who logs in, or with what, as they can
    write there."""
    places = [os.path.join(FOLDER, name) for name in (*tree()[1], "config", OURS, "authorized_keys",
                                                      "authorized_keys2")]
    found = []
    for path in places:
        with contextlib.suppress(OSError):
            if os.stat(path).st_mode & 0o022:
                found.append(path)
    return found


def enclose():
    """Answers "enclose"."""
    for path in open_to_others():
        os.chmod(path, stat.S_IMODE(os.stat(path).st_mode) & ~0o022)
    return {}


def beginnings():
    """Returns how the files begin that the scripts write in ~/.ssh: a key, settings of MGEM's own, a note of
    sshrename.py, and settings of the person, which begin as they do now."""
    found = {*KEY_BEGINS, BEGINNING.encode(), INCLUDE, sshrename.NOTE_BEGINS}
    for path in {path for _, path, *_ in settings(FOLDER)}:
        with contextlib.suppress(Refused):
            found.add(read(path))
    return tuple(one[:MOST_BEGINNING] for one in found if one)


def sweep():
    """Takes away the files that a script that was killed has left in ~/.ssh, with what it was writing. It is deleted
    only when it has the name of one, is the person's own, and is empty or begins as one of beginnings()."""
    with contextlib.suppress(Refused):
        ours = beginnings()
        for name in names():
            if not LEFTOVER.fullmatch(os.path.basename(name)):
                continue
            with contextlib.suppress(OSError):
                how = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
                with open(os.open(os.path.join(FOLDER, name), how), "rb") as file:
                    # One that is being written is locked.
                    fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    facts = os.fstat(file.fileno())
                    if not stat.S_ISREG(facts.st_mode) or facts.st_uid != os.getuid() \
                            or time.time() - facts.st_mtime <= LEFT_AFTER:
                        continue
                    begins = file.read(MOST_BEGINNING)
                    if not begins or begins.startswith(ours):
                        os.unlink(os.path.join(FOLDER, name))


if __name__ == "__main__":
    clear()
    sweep()
    serve({"list": show_all, "propose": propose, "make": make, "remake": remake, "password": password, "copy": copy,
           "export": export, "backup": backup, "load": load, "unload": unload, "look": look, "import": take,
           "delete": delete, "computers": show_computers, "aim": aim, "use": use, "renaming": renaming,
           "rename": rename, "close": close, "enclose": enclose})
