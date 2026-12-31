# SPDX-License-Identifier: GPL-3.0-or-later
"""Gives the files of a key other names in ~/.ssh, and the lines of the settings that name them. The old and the new
name are written down first, so that the next script finishes what one that was ended has begun, whatever step it had
come to. What is to be done for that is found out anew from the files that are there."""
import contextlib
import fcntl
import json
import os
import stat

from keeping import SSH_FOLDER as FOLDER, Refused, held_folder, put, seen
from sshsettings import OURS, renamed, reword

# Where the names are written down, how that begins, and bytes of it that are read. In so few no brackets stand too deep
# for Python.
NOTE, NOTE_BEGINS, MOST_NOTE = os.path.join(FOLDER, ".mgem-renaming"), b'{"old": ', 20_000
# What the name of a key's own file is followed by in the names of those that go with it.
BESIDE = (".pub", "-cert.pub")
# In bytes, so that a file system takes the name of a certificate for it too.
MOST_NAME = 100
# Names in the folder that ssh gives a meaning, which no key is to get.
RESERVED = {"config", "authorized_keys", "authorized_keys2", "known_hosts", "known_hosts2", "rc", "environment",
            "allowed_signers", "authorized_principals", "revoked_keys", "ssh_config", "sshd_config", "ssh_known_hosts",
            "ssh_known_hosts2", OURS}


def unfit(file):
    """Returns why a new key's file cannot have a name, whatever is there, or nothing."""
    # The letters come before the length, as not all of them can be counted in bytes.
    for problem, holds in (("slash", lambda: "/" in file), ("leading", lambda: file.startswith((".", "-"))),
                           ("control", lambda: file != seen(file)), ("odd", lambda: "\\" in file or "${" in file),
                           ("long", lambda: len(file.encode()) > MOST_NAME),
                           ("certname", lambda: file.endswith(("-cert", "-cert.pub"))),
                           ("pubname", lambda: file.endswith(".pub")),
                           # ssh-keygen writes NAME.old anew.
                           ("reserved", lambda: file in RESERVED or file.endswith(".old"))):
        if holds():
            return problem
    return ""


@contextlib.contextmanager
def alone():
    """Waits until no other script gives names in ~/.ssh, and keeps the others waiting."""
    hold = os.open(FOLDER, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
    try:
        # Not every drive can lock.
        with contextlib.suppress(OSError):
            fcntl.flock(hold, fcntl.LOCK_EX)
        yield
    finally:
        os.close(hold)


def told(data):
    """Returns the new names by the old ones that a note tells of, the key itself first. One that tells of anything else
    than a key that gets another name in its folder is refused as "unfinished"."""
    try:
        note = json.loads(data)
        old, new, beside = note["old"], note["new"], note["beside"]
        folder, file = os.path.split(new)
        fits = (os.path.dirname(old) == folder and old != new and file != "" and not unfit(file)
                and os.path.basename(old) not in RESERVED and not {"", ".", ".."}.intersection(old.split("/"))
                and "\0" not in old and set(beside) <= set(BESIDE))
    except (ValueError, TypeError, LookupError, AttributeError) as error:
        raise Refused("unfinished") from error
    if not fits:
        raise Refused("unfinished")
    return {old + end: new + end for end in ("", *beside)}


def noted():
    """Returns what told() does of the note that is there. It is believed only when nobody else can have written it: a
    plain file of the person's own, in a folder of their own. Where others can write, it is refused as "halfway"."""
    about = os.stat(FOLDER)
    if about.st_uid != os.getuid() or about.st_mode & 0o022:
        raise Refused("halfway")
    with open(os.open(NOTE, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC), "rb") as file:
        facts = os.fstat(file.fileno())
        if not stat.S_ISREG(facts.st_mode) or facts.st_uid != os.getuid() or facts.st_nlink != 1 \
                or facts.st_mode & 0o022:
            raise Refused("unfinished")
        data = file.read(MOST_NOTE + 1)
    if len(data) > MOST_NOTE:
        raise Refused("unfinished")
    return told(data)


def same(one, other):
    """Returns whether two names are those of one file, or None when one of them is not there."""
    with contextlib.suppress(FileNotFoundError):
        return os.path.samestat(os.lstat(one), os.lstat(other))
    return None


def carry(moves, lines, back=False):
    """Takes a new name from any step to its end. Until the settings have it the files have both, so that ssh finds the
    key at any moment. Nothing is done when the key is gone or something else has the new name, as "gone" and "inuse".
    On the way back, a file that is so is passed over, and all of them when it is the key."""
    first = next(iter(moves))
    with held_folder(os.path.dirname(first)) as at:
        places = [[os.path.join(at, os.path.basename(name)) for name in names] for names in moves.items()]
        if back and same(*places[0]) is False:
            places = []
        elif not back and not any(map(os.path.lexists, places[0])):
            raise Refused("gone")
        elif not back and any(same(*names) is False for names in places):
            raise Refused("inuse")
        for old, new in places:
            if os.path.lexists(old) and not os.path.lexists(new):
                os.link(old, new, follow_symlinks=False)
        reword(lines)
        for old, new in places:
            if same(old, new):
                os.unlink(old)


def settle():
    """Calls finish() when there is something to finish, and returns what it does."""
    if not os.path.lexists(NOTE):
        return ""
    with alone():
        return finish()


def finish():
    """Finishes what a script that was ended has begun, or takes it back where it cannot be done. Returns nothing, or
    why neither was done: "halfway" as long as others can write in ~/.ssh, and "unfinished" when the note is no good or
    the files cannot be changed. The note stays then. It is for one that is alone()."""
    if not os.path.lexists(NOTE):
        return ""
    try:
        moves = noted()
        try:
            carry(moves, renamed(FOLDER, moves))
        except (Refused, OSError):
            undone = {new: old for old, new in moves.items()}
            carry(undone, renamed(FOLDER, undone), back=True)
        os.unlink(NOTE)
    except Refused as refused:
        return "halfway" if str(refused) == "halfway" else "unfinished"
    except OSError:
        return "unfinished"
    return ""


def rename(moves, lines):
    """Gives files their new names, by the old ones with the key itself first, and changes the lines that renamed()
    returned. All of it is done or nothing. It is for one that is alone(), after finish()."""
    old, new = next(iter(moves.items()))
    note = json.dumps({"old": old, "new": new, "beside": [name.removeprefix(old) for name in moves][1:]}).encode()
    # What could not be finished is not begun.
    told(note)
    try:
        put(NOTE, note, 0o600, True, lambda: None)
        try:
            carry(moves, lines)
        except (Refused, OSError):
            carry({new: old for old, new in moves.items()},
                  [(path, number, becomes, was) for path, number, was, becomes in lines], back=True)
            os.unlink(NOTE)
            raise
    except OSError as error:
        raise Refused("inuse" if isinstance(error, FileExistsError) else "unwritten") from error
    # It is done. A note that stays is taken away by the next script.
    with contextlib.suppress(OSError):
        os.unlink(NOTE)
