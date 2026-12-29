#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""The GPG keys of the person who uses the computer, by gpg. keeping.py says what it can be asked.

gpg uses the person's folder, and asks for passwords by pinentry. Of the person's settings of gpg only the lines count
that say where the keys are: others could change what it answers. It is kept from reaching the network by itself: only
"find" and "send" do, and ask the server that is named. A key is always meant by its whole fingerprint."""
import contextlib
import hashlib
import os
import re
import shutil
import signal
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gpgkey import FINGERPRINT, TERM, changes, listed  # noqa: E402
from keeping import LONG_PATIENCE, PATIENCE, TOLD, Refused, plain, read, run, save, serve, vacant  # noqa: E402

HOME = os.environ.get("GNUPGHOME") or os.path.expanduser("~/.gnupg")
# Where gpg keeps the keys, unless its settings name another place by one of the lines after that.
RINGS = ("pubring.kbx", "pubring.gpg", "public-keys.d/pubring.db")
PLACES = re.compile(r"\s*(no-default-keyring|(?:primary-)?keyring|trustdb-name)(?:\s+(.*?))?\s*")
# Seconds that gpg gets to end by itself after it was stopped.
GRACE = 4
# Keys of one file, and those that a server is asked for.
MOST_KEYS, MOST_FOUND = 200, 5
ADDRESS = re.compile(r"[^\s<>()\"@,;:\\]{1,64}@[^\s<>()\"@,;:\\]{1,190}")
SERVER = re.compile(r"hkps?://[a-z0-9.-]{1,200}(:\d{1,5})?")
# The codes of libgpg-error that mean something to the person, without the part that says where they come from.
PROBLEMS = {11: "wrong", 17: "gone", 27: "nothing", 58: "nothing", 85: "prompt", 99: "cancelled", 198: "cancelled",
            304: "there"}
# What was shown last, by the fingerprints of the keys: the bytes with each that was found, and the names of each that
# is here.
held, named = {}, {}


def settings():
    """Returns the files that gpg reads the person's settings from, as it tells them. There can be one for its version,
    such as gpg.conf-2, which counts in place of gpg.conf, and one for the whole computer."""
    files = []

    def hear(line, told):
        found = re.fullmatch(r"gpg: reading options from '(/.*)'", line)
        if found and not told:
            files.append(found[1])

    code, _ = run(["/usr/bin/env", "LC_ALL=C", "/usr/bin/gpg", "--batch", "--no-tty", "--debug", "0", "--gpgconf-list"],
                  hear=hear)
    # Without this the usual key ring would be read, and deleted from, though the settings may name another.
    if code != 0 and not files:
        raise Refused("unlisted")
    return files


def places():
    """Returns the options for the key rings that the person's settings name, which are the same from any folder."""
    lines = [line for file in settings() for line in os.fsdecode(read(file)).split("\n")]
    options = []
    for found in filter(None, map(PLACES.fullmatch, lines)):
        place = (found[2] or "").strip('"')
        if place and "/" not in place:
            place = os.path.join(HOME, place)
        options += ["--" + found[1], *([place] if place else [])]
    return options


class Answer:
    """What came of a run of gpg: its exit "code", what it printed as "output", and "said", the lines of its status,
    each a list of words. The function "also" gets each line that gpg tells, and whether it is one of its status. It
    uses the person's keys, unless "home" is another folder."""

    def __init__(self, words, given=b"", asking=False, home=None, also=None):
        self.said, asked = [], False

        def hear(line, told):
            nonlocal asked
            if also:
                also(line, told)
            if not told:
                # It has nothing to say while all goes well. After a password that was not given it would ask for
                # the next part of the key, and then change only that.
                return asked and "--change-passphrase" in words
            word, *rest = line.removeprefix("[GNUPG:] ").split(" ") or [""]
            self.said.append([word, *rest])
            asked = asked or word == "PINENTRY_LAUNCHED"
            return asking and word == "ERROR"

        place = ["--homedir", home] if home else places()
        self.code, self.output = run(
            ["/usr/bin/gpg", "--no-options", *place, "--batch", "--no-tty", "--utf8-strings", "--status-fd", TOLD,
             "--no-auto-key-locate", *([] if "--keyserver" in words else ["--disable-dirmngr"]), *words],
            given, LONG_PATIENCE if asking else PATIENCE, hear)
        self.asked = asked

    def all(self, name):
        """Returns the words after each status of this name."""
        return [words for word, *words in self.said if word == name]

    def well(self):
        """Returns whether all was done."""
        return self.code == 0 and not self.all("ERROR") and not self.all("FAILURE")

    def problem(self, usual="failed"):
        """Returns why something was not done, or the usual word when gpg does not say it."""
        # A pinentry that finds no way to show its window falls back to a terminal, which there is none of.
        if any(re.search(r"\b(curses|tty)$", words[1]) for words in self.all("PINENTRY_LAUNCHED") if len(words) > 1):
            return "prompt"
        codes = [int(words[1].split("_")[0]) & 0xffff for name in ("ERROR", "FAILURE") for words in self.all(name)
                 if len(words) > 1 and words[1].split("_")[0].isdigit()]
        return next((PROBLEMS[code] for code in codes if code in PROBLEMS), "locked" if self.asked else usual)


def gpg(*words, also=None):
    """Runs gpg for something that is to ask for a password, and returns its Answer. What fails is refused."""
    answer = Answer(words, asking=True, also=also)
    if not answer.well():
        raise Refused(answer.problem())
    return answer


@contextlib.contextmanager
def elsewhere():
    """Makes a folder for gpg that has nothing of the person's, and takes it away afterwards with what gpg started."""
    with tempfile.TemporaryDirectory(prefix="mgem-keys-", dir=os.environ.get("XDG_RUNTIME_DIR")) as folder:
        try:
            yield folder
        finally:
            # Told to end, dirmngr first waits for a server that does not answer.
            asked = run(["/usr/bin/gpg-connect-agent", "--homedir", folder, "--no-autostart", "--dirmngr",
                         "GETINFO pid", "/bye"])[1]
            for pid in re.findall(rb"(?m)^D (\d+)$", asked):
                with contextlib.suppress(ProcessLookupError):
                    os.kill(int(pid), signal.SIGKILL)
            for words in (["--kill", "all"], ["--remove-socketdir"]):
                run(["/usr/bin/gpgconf", "--homedir", folder, *words])


def agent(command, grips):
    """Gives gpg-agent a command for each of some secret parts, and returns what it says, as lines of words."""
    if not all(re.fullmatch("[0-9A-F]{40}", grip) for grip in grips):
        raise Refused("failed")
    if not grips:
        return []
    told = run(["/usr/bin/gpg-connect-agent"], "".join(f"{command} {grip}\n" for grip in grips).encode())[1]
    lines = [line.split() for line in told.decode(errors="replace").split("\n")]
    if sum(words[:1] in (["OK"], ["ERR"]) for words in lines) < len(grips):
        # It could not be asked, which is not the same as that it has none of them.
        raise Refused("failed")
    return lines


def facts(grips):
    """Returns how the secret parts that are here are kept, by their numbers, and how gpg-agent has marked them. "P" is
    with a password, and a mark with an "S" is for SSH."""
    # S KEYINFO grip type serial id cached protection fingerprint ttl marks
    return {words[2]: (words[7], words[10]) for words in agent("KEYINFO --with-ssh", grips)
            if words[:2] == ["S", "KEYINFO"] and len(words) > 10}


def forget(grips):
    """Deletes secret parts, and returns whether they are gone."""
    agent("DELETE_KEY --force", grips)
    return not facts(grips)


def kept(grip):
    """Returns the file where gpg-agent keeps a secret part."""
    return os.path.join(HOME, "private-keys-v1.d", grip + ".key")


def users(keys):
    """Returns what uses each secret part that is here, by their numbers, where these are all the keys there are: the
    fingerprints of keys, "ssh", and "mail" for the certificates of gpgsm."""
    uses = {}
    for key in keys:
        for grip in key.grips():
            uses.setdefault(grip, set()).add(key.id)
    for grip, (_, marks) in facts(list(uses)).items():
        if "S" in marks:
            uses[grip].add("ssh")
        with contextlib.suppress(Refused):
            if re.search(rb"(?mi)^Use-for-ssh:[ \t]*(yes|[1-9])", read(kept(grip))):
                uses[grip].add("ssh")
    if uses and os.path.exists("/usr/bin/gpgsm"):
        listing = run(["/usr/bin/gpgsm", "--no-options", "--batch", "--no-tty", "--disable-dirmngr", "--with-colons",
                       "--with-keygrip", "--list-keys"])[1]
        for grip in re.findall(r"(?m)^grp:+([0-9A-F]{40}):", listing.decode(errors="replace")):
            if grip in uses:
                uses[grip].add("mail")
    return uses


def certificate(fingerprint):
    """Returns where gpg puts the certificate that takes back a key, which it writes when it makes one."""
    return os.path.join(HOME, "openpgp-revocs.d", fingerprint + ".rev")


def everything():
    """Returns all keys that are here."""
    # Asked for keys, gpg would make the files of one who does not use it.
    if not any(os.path.exists(os.path.join(HOME, ring)) for ring in RINGS) and not places():
        return []
    answer = Answer(["--with-colons", "--with-secret", "--with-keygrip", "--with-subkey-fingerprint", "--list-keys"])
    if answer.code != 0:
        raise Refused("unlisted")
    return listed(answer.output)[0]


def actions(key, keys):
    """Returns what can be done with a key, where these are all there are."""
    return key.actions(any(one.vouches() for one in keys), os.path.isfile(certificate(key.id)))


def chosen(fingerprint, action):
    """Returns the key with a fingerprint. One that is not here, or that this cannot be done with, is refused."""
    keys = everything()
    key = next((key for key in keys if key.id == fingerprint), None)
    if not key:
        raise Refused("gone")
    if action not in actions(key, keys):
        raise Refused("impossible")
    return key


def show_all():
    """Answers "list"."""
    keys = everything()
    uses = users(keys)
    named.clear()
    named.update((key.id, key.names) for key in keys)
    return {"keys": [{**key.described(), "actions": actions(key, keys),
                      "shared": sorted(set().union(*(uses[grip] for grip in key.grips())) - {key.id})}
                     for key in keys],
            "actions": ["make", "look", "find"]}


class Making:
    """Follows gpg while it makes a key. Told to stop, the script ends the window that asks for the password and then
    waits for gpg, which gives up without one. When the password was given already gpg soon ends with a whole key. It is
    cut off when it does not, such as when another program holds the key ring.

    When there is no key in the end, those parts are deleted that gpg-agent said to have made for this run."""

    def __init__(self):
        self.grips, self.asker, self.leaving = [], None, False

    def __enter__(self):
        self.usual = signal.signal(signal.SIGTERM, self.stop)
        signal.signal(signal.SIGALRM, lambda *_: sys.exit(1))
        return self

    def __exit__(self, *_):
        signal.signal(signal.SIGALRM, signal.SIG_IGN)
        if self.grips:
            forget(set(self.grips) - {part["grip"] for key in everything() for part in key.parts})
        signal.signal(signal.SIGTERM, self.usual)
        if self.leaving:
            sys.exit(1)

    def stop(self, *_):
        """Ends the window for the password, now or when it comes, and with it the script."""
        if not self.leaving:
            signal.alarm(GRACE)
        self.leaving = True
        if self.asker:
            with contextlib.suppress(ProcessLookupError, PermissionError):
                os.kill(self.asker, signal.SIGTERM)

    def hear(self, line, told):
        """Gets a line that gpg tells."""
        made = re.search(r"chan_\d+ <- S KEYGRIP ([0-9A-F]{40})$", line)
        asks = re.search(r" PINENTRY_LAUNCHED (\d+) ", line)
        if not told and made:
            self.grips.append(made[1])
        elif told and asks:
            self.asker = int(asks[1])
            if self.leaving:
                self.stop()


def make(name, address, again=False):
    """Answers "make". gpg chooses the kind of key, Ed25519 with a part of its own for encrypting, and writes the
    certificate that takes it back."""
    if not plain(name) or len(name) > 100 or re.search(r"[<>()@\"]", name):
        raise Refused("name")
    if not plain(address) or not ADDRESS.fullmatch(address):
        raise Refused("address")
    if not os.path.isdir(HOME):
        # Without its options gpg does not make its folder, and with them it also says there how keys are kept.
        run(["/usr/bin/gpg", "--batch", "--no-tty", "--list-keys"])
    with Making() as making:
        # What it says to gpg-agent tells which secret parts are its own. Passwords are not in that.
        answer = gpg(*(["--yes"] if again else []), "--debug", "ipc", "--logger-fd", "2", "--quick-generate-key", "--",
                     f"{name} <{address}>", "default", "default", TERM, also=making.hear)
    made = [words[1] for words in answer.all("KEY_CREATED") if len(words) > 1]
    if not made:
        raise Refused("failed")
    return {"id": made[0]}


def renew(id):
    """Answers "renew". What gpg calls all parts are only those that have not ended yet, so they are named."""
    key = chosen(id, "renew")
    parts = key.renewable()
    first = [part for part in parts if part is key.parts[0]]
    others = [part["print"] for part in parts if part is not key.parts[0]]
    if first:
        gpg("--quick-set-expire", "--", key.id, TERM)
    if others:
        try:
            gpg("--quick-set-expire", "--", key.id, TERM, *others)
        except Refused as refused:
            raise Refused("partly" if first else str(refused)) from refused
    return {}


def password(id):
    """Answers "password". Each part of a key has its own, so it can end between two of them."""
    key = chosen(id, "password")
    files = [kept(part["grip"]) for part in key.parts if part["held"]]
    before = [hashlib.sha256(read(file)).digest() for file in files]
    answer = Answer(["--change-passphrase", "--", key.id], asking=True)
    # Its exit code is 0 after a refusal, and not 0 when a part of the key is kept elsewhere.
    if ["keyedit.passwd"] not in answer.all("SUCCESS"):
        raise Refused("halfway" if before != [hashlib.sha256(read(file)).digest() for file in files]
                      else answer.problem())
    return {}


def trust(id):
    """Answers "trust": signs all names of a key for this computer alone, with one's own. They have to be those that
    were shown last."""
    key = chosen(id, "trust")
    if named.get(id) != key.names:
        raise Refused("changed")
    own_one = next(one for one in everything() if one.vouches())
    gpg("--local-user", own_one.id, "--quick-lsign-key", "--", key.id)
    return {}


def own(id):
    """Answers "own": a key that came from a file is one's own, and others can be trusted by it."""
    gpg("--quick-set-ownertrust", "--", chosen(id, "own").id, "ultimate")
    return {}


def export(id, path, replace=False):
    """Answers "export"."""
    key = chosen(id, "export")
    vacant(path, replace)
    answer = Answer(["--armor", "--export", "--", key.id])
    if not answer.well() or answer.all("EXPORTED") != [[key.id]]:
        raise Refused("failed")
    save(path, answer.output, replace, secret=False)
    return {}


def locked(key):
    """Returns whether every secret part of a key has a password."""
    grips = [part["grip"] for part in key.parts if part["held"]]
    found = facts(grips)
    return all(grip in found and found[grip][0] == "P" for grip in grips)


def backup(id, path, replace=False):
    """Answers "backup". gpg locks what it exports with the password of the key, so there has to be one."""
    key = chosen(id, "backup")
    vacant(path, replace)
    if not locked(key):
        raise Refused("open")
    answer = gpg("--armor", "--export-secret-keys", "--", key.id)
    if answer.all("EXPORTED") != [[key.id]] or b"PRIVATE KEY" not in answer.output[:100]:
        raise Refused("failed")
    save(path, answer.output, replace)
    return {}


def revocation(id, path, replace=False):
    """Answers "revocation"."""
    key = chosen(id, "revocation")
    save(path, read(certificate(key.id)), replace)
    return {}


def at(server):
    """Returns the options to ask a server."""
    if not SERVER.fullmatch(server):
        raise Refused("server")
    return ["--keyserver", server]


def send(id, server):
    """Answers "send"."""
    key = chosen(id, "send")
    options = at(server)
    # A server that could not be reached before is tried again.
    run(["/usr/bin/gpgconf", "--reload", "dirmngr"])
    answer = Answer([*options, "--send-keys", "--", key.id])
    if not answer.well():
        raise Refused(answer.problem("offline"))
    return {}


def tried(data, here):
    """Returns the keys as they would be after some bytes were taken in, by their fingerprints. "here" are the
    fingerprints of those that are here now."""
    with elsewhere() as folder:
        def after(more):
            Answer(["--import"], more, home=folder)
            return {key.id: key for key in listed(Answer(["--with-colons", "--with-subkey-fingerprint", "--list-keys"],
                                                         home=folder).output)[0]}

        # What cannot be compared is not to look as if nothing would change.
        if here and after(Answer(["--export", "--", *here]).output).keys() != set(here):
            raise Refused("unlisted")
        return after(data)


def shown(data):
    """Returns the keys in some bytes, as "look" answers them, and holds them to be taken in. They are read in a folder
    that has nothing of the person's, and not kept there."""
    with elsewhere() as folder:
        answer = Answer(["--with-colons", "--with-keygrip", "--with-subkey-fingerprint", "--show-keys"], data,
                        home=folder)
    keys, revoked = listed(answer.output)
    if not keys and not revoked:
        raise Refused("keyless")
    if len(keys) + len(revoked) > MOST_KEYS:
        raise Refused("many")
    here = {key.id: key for key in everything()}
    whole = {key.id for key in keys}
    then = tried(data, [one for one in dict.fromkeys([*whole, *revoked]) if one in here])
    found = []
    for key in keys:
        known, after = here.get(key.id), then.get(key.id)
        about = {**key.described(), "known": bool(known), "private": key.private, "secret": "none", "changes": None}
        if after and after.parts[0]["state"] == "r":
            about["state"] = "revoked"
        if known and after:
            about["changes"] = changes(known, after)
        found.append(about)
    for one in dict.fromkeys(revoked):
        # The listing says who has signed a certificate, and a key can name another that may take it back.
        if one not in whole and one in here and one in then and then[one].parts[0]["state"] == "r":
            found.append({**here[one].described(), "state": "revoked", "known": True, "private": False,
                          "changes": changes(here[one], then[one])})
    if not found:
        raise Refused("foreign")
    held.update(dict.fromkeys((one["id"] for one in found), data))
    return found


def look(path):
    """Answers "look"."""
    held.clear()
    return {"keys": shown(read(path))}


def searched(options, text, folder):
    """Returns the fingerprints of the keys that a server has for an address."""
    answer = Answer([*options, "--with-colons", "--search-keys", "--", text], home=folder)
    if not answer.well():
        raise Refused(answer.problem("offline"))
    lines = [line.split(":") for line in answer.output.decode(errors="replace").split("\n")]
    wanted = [line[1].upper() for line in lines if line[0] == "pub" and len(line) > 1
              and FINGERPRINT.fullmatch(line[1].upper())]
    if not wanted:
        raise Refused("nothing")
    return list(dict.fromkeys(wanted))


def find(text, server):
    """Answers "find". The server only says which keys it has for an address. What is told of them is read from the keys
    themselves. What it sends goes to another folder than the person's, as gpg takes in some of it unasked."""
    held.clear()
    text = text.strip()
    digits = re.sub(r"\s", "", text).upper().removeprefix("0X")
    if FINGERPRINT.fullmatch(digits):
        wanted = [digits]
    elif plain(text) and ADDRESS.fullmatch(text):
        wanted = None
    else:
        raise Refused("unclear")
    options = at(server)
    found, problem = [], "nameless"
    with elsewhere() as folder:
        # The person may have said there how the network is reached.
        with contextlib.suppress(FileNotFoundError):
            shutil.copy(os.path.join(HOME, "dirmngr.conf"), folder)
        wanted = wanted or searched(options, text, folder)
        for one in wanted[:MOST_FOUND]:
            # gpg passes over a key that is not the one that was asked for.
            answer = Answer([*options, "--keyserver-options", "import-export", "--recv-keys", "--", one],
                            home=folder)
            if answer.output:
                # A key without a name is taken in only to add to one that is here.
                found += [key for key in shown(answer.output)
                          if key["id"] == one and (key["known"] or key["name"] or key["address"])]
            elif not answer.well():
                problem = answer.problem("nameless" if answer.all("IMPORT_RES") else "offline")
    if not found:
        raise Refused(problem)
    return {"keys": found, "more": len(wanted) > MOST_FOUND}


def take(ids):
    """Answers "import": takes in the bytes that were shown with these keys, and nothing that was not. "left" is how
    many of the keys gpg did not take."""
    if not ids or not all(one in held for one in ids):
        raise Refused("gone")
    taken, revoked = set(), 0
    for data in {held[one] for one in ids}:
        answer = Answer(["--import"], data)
        taken.update(words[1] for words in answer.all("IMPORT_OK") if len(words) > 1)
        # The ninth number counts what was taken back, by a certificate alone too.
        revoked += sum(int(words[8]) for words in answer.all("IMPORT_RES") if len(words) > 8)
    left = len(set(ids) - taken) - revoked
    if not taken and not revoked:
        raise Refused("unimported")
    held.clear()
    return {"left": max(0, left)}


def delete(id, typed):
    """Answers "delete". "stays" says whether a secret part is still here: those of a key that is not said to be one's
    own, and those that something else uses."""
    key = chosen(id, "delete")
    if " ".join(typed.split()) != key.described()["typed"] and "".join(typed.split()).upper() != key.id[-8:]:
        raise Refused("untyped")
    keys = everything()
    uses = users(keys)
    ending = {grip for grip in key.grips() if key.own and uses[grip] == {key.id}}
    if not forget(ending):
        raise Refused("kept")
    # gpg does not delete the public part while gpg-agent has the secret one, so it gets a gpg-agent that has none.
    with elsewhere() as folder:
        with contextlib.suppress(FileNotFoundError):
            shutil.copy(os.path.join(HOME, "common.conf"), folder)
        theirs, link = (run(["/usr/bin/gpgconf", "--homedir", home, "--list-dirs", "keyboxd-socket"])[1].strip()
                        for home in (HOME, folder))
        run(["/usr/bin/gpgconf", "--homedir", folder, "--create-socketdir"])
        os.symlink(theirs, link)
        try:
            where = places()
            rings = [os.path.join(HOME, ring) for ring in RINGS[:2] if "--no-default-keyring" not in where]
            # It goes from one key ring at a time.
            for _ in range(sum(one.id == key.id for one in keys)):
                Answer(["--trustdb-name", os.path.join(HOME, "trustdb.gpg"), "--no-default-keyring",
                        *(word for ring in rings if os.path.exists(ring) for word in ("--keyring", ring)),
                        *where, "--yes", "--delete-keys", "--", key.id], home=folder)
        finally:
            # What is ended with the folder is not to be the person's.
            os.unlink(link)
    if any(one.id == key.id for one in everything()):
        raise Refused("remains" if ending else "failed")
    return {"stays": bool(key.grips() - ending)}


if __name__ == "__main__":
    serve({"list": show_all, "find": find, "look": look, "import": take, "make": make, "renew": renew,
           "password": password, "trust": trust, "own": own, "export": export, "backup": backup,
           "revocation": revocation, "send": send, "delete": delete})
