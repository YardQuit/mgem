# SPDX-License-Identifier: GPL-3.0-or-later
"""What the scripts for the kinds of keys have in common: how they are asked, how they run the program that does the
work, and how they read and save files.

A script reads requests from its standard input, a JSON object on each line, and answers each with one line. "do" says
what is to be done, and the rest is what that needs:

    list                          "keys", all there are, and "actions", what can be done without one of them
    find     text server          looks for the keys of others at a server: "keys", which are not taken in
    look     path                 the same for what is in a file
    import   ids                  takes in some of the "keys" that find or look answered last
    make     name address again   makes a key and answers its "id", a second one for a name only if "again" is true

The others are about one key, by its "id". Those with a "path" write a file there, over another one only if "replace"
is true:

    renew, password, trust, own
    export, backup, revocation    path replace
    send                          server
    delete                        typed, which has to be what the key has as "typed", or the last eight digits of its
                                  fingerprint; answers "stays", whether a secret part is still here

A key has a "kind" and an "id", its "name" and "address", and "others", names that it also has, each with "name" and
"trusted"; "uses", some of "sign", "encrypt", "login" and "certify"; "begins" and "ends", in seconds since 1970, or
null; "secret", which is "here", "part", "card" or "none"; "own", whether it is the person's, which a secret part alone
does not say; "fingerprint", "make", "state", which is "good", "revoked" or "unusable"; "trusted", which is about the
name that is shown; "comparable", whether all its names are told of; "typed" and "actions", what can be done with it;
"end", the end of its fingerprint, which can be typed as well; and "shared", what else uses its secret parts, so that
they stay when it is deleted: "ssh", "mail" and the ids of other keys.

One of the kind "ssh" is a file, and also has "file", its name in the folder of SSH; "locked", whether its secret part
has a password, or null; "loaded", whether ssh-agent has it, or null without one; "hosts", the computers that the
settings of SSH use it for, and "admitted", whether it may log in to this account; and what is odd: "weak", a kind that
is too easily broken, "exposed", others here can read its secret part, "linked", its file is a link to another place,
"mismatched", the public file beside it is that of another key, "crowded", its file has more in it than one key,
"links", the names of links in the folder that lead to it, and "certificate". Its "secret" can also be "unread", when
what is there is no key that can be read, or "unsure", when it is a public part beside a secret file that does not say
which key it is. A secret file like that has no fingerprint. Deleting one answers "stays" as "link", "agent" or
"unsure", or as an empty text, which it also is when ssh-agent says that it has no keys. Taking one in answers whether
it is "locked". It has these requests:

    copy                          "text", the public part
    load, unload                  gives it to ssh-agent, and takes it from there
    remake                        makes a new key to take its place, and answers the "id" of that

One that find or look answered also has "known", whether it is here already; "private", whether its secret part comes
with it; and "changes", null or what taking it in does to the one that is here: "revoked" alone, or "lost" and "added",
how many parts are taken back and how many are new, "ends", a list with the new end, "names" that are new and "dropped",
names that are taken back, each with their "count" and "some" of them.

What cannot be done is answered with a "problem", a word. Passwords are never a part of this: the programs ask for
them by pinentry."""
import contextlib
import fcntl
import json
import os
import re
import resource
import selectors
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unicodedata

# Stands in a command for the number of the file on which the program tells how it goes.
TOLD = "{told}"
# Seconds for what needs nobody, and for what a person or a server has to answer.
PATIENCE, LONG_PATIENCE = 60, 600
# Bytes that a program may answer, that a file may have, and letters in a name.
MOST_ANSWER, MOST_FILE, MOST_NAME = 100_000_000, 10_000_000, 200
# How the names of the folders in memory begin in which something is worked on, and the whole form of one.
WORKPLACE = "mgem-keys-"
WORKPLACES = re.compile(WORKPLACE + "[a-z0-9_]{8}")
# Letters by their kind that cannot be seen, beside those that say so themselves.
UNSEEN = "\u034f\u115f\u1160\u17b4\u17b5\u2800\u3164\uffa0"


class Refused(Exception):
    """Something was not done. Holds the problem, and more to answer with it."""

    def __init__(self, problem, **more):
        super().__init__(problem)
        self.more = more


def seen(text):
    """Returns a text without the letters that cannot be seen."""
    return "".join(letter for letter in text if letter not in UNSEEN and unicodedata.category(letter)[0] != "C")


def plain(text):
    """Returns whether a text has only letters that can be seen and typed, and single spaces between them."""
    return bool(text) and text == " ".join(text.split()) and text == seen(text)


def stopped(process):
    """Ends a program and closes what leads to it."""
    process.kill()
    process.wait()
    for file in (process.stdin, process.stdout, process.stderr):
        file.close()


def run(command, given=b"", patience=PATIENCE, hear=None, files=(), settings=None):
    """Runs a program, without a shell, and hands it some bytes. Returns its exit code and what it printed. It also gets
    the open files that are named by their numbers, and more settings for its environment.

    The function "hear" gets each line of what it tells, as text, and whether that came by TOLD and not as an error. It
    returns true to end the program, whose code is None then. The program also ends when this one does."""
    told, tell = os.pipe()
    process = subprocess.Popen(
        ["/usr/bin/setpriv", "--pdeathsig", "KILL", "--", *(str(tell) if word == TOLD else word for word in command)],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, pass_fds=(tell, *files), bufsize=0,
        env={**os.environ, **(settings or {})})
    os.close(tell)
    until, output, given = time.monotonic() + patience, bytearray(), memoryview(given)
    into, out, error = (file.fileno() for file in (process.stdin, process.stdout, process.stderr))
    lines = {told: bytearray(), error: bytearray()}
    try:
        with selectors.DefaultSelector() as ready:
            os.set_blocking(into, False)
            ready.register(into, selectors.EVENT_WRITE)
            for file in (told, error, out):
                ready.register(file, selectors.EVENT_READ)
            while ready.get_map():
                now = ready.select(max(0, until - time.monotonic()))
                if not now:
                    raise Refused("slow")
                for file in (key.fd for key, _ in now):
                    if file == into:
                        try:
                            given = given[os.write(into, given[:65536]):] if given else given
                        except BrokenPipeError:
                            given = given[:0]
                        if not given:
                            ready.unregister(into)
                            process.stdin.close()
                        continue
                    data = os.read(file, 65536)
                    if not data:
                        ready.unregister(file)
                    elif file == out:
                        output += data
                    else:
                        *whole, rest = (lines[file] + data).split(b"\n")
                        lines[file] = rest
                        if hear and any([hear(line.decode(errors="replace"), file == told) for line in whole]):
                            return None, bytes(output)
                    if len(output) + len(lines[told]) + len(lines[error]) > MOST_ANSWER:
                        raise Refused("large")
            return process.wait(max(0.1, until - time.monotonic())), bytes(output)
    except subprocess.TimeoutExpired as problem:
        raise Refused("slow") from problem
    finally:
        stopped(process)
        os.close(told)


def read(path):
    """Returns the bytes of a file. What is no file, or a very large one, is refused."""
    try:
        # Not waiting for a pipe that nobody writes to.
        with open(os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NONBLOCK), "rb") as file:
            facts = os.fstat(file.fileno())
            if not stat.S_ISREG(facts.st_mode):
                raise Refused("unread")
            data = file.read(MOST_FILE + 1)
    except (OSError, ValueError) as error:
        raise Refused("unread") from error
    if len(data) > MOST_FILE:
        raise Refused("large")
    return data


def memory():
    """Returns the person's folder that is in memory."""
    folder = os.environ.get("XDG_RUNTIME_DIR")
    if not folder:
        raise Refused("placeless")
    return folder


def grasp(path):
    """Opens a folder to be locked, and returns the number of that."""
    return os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)


def claimed():
    """Makes a folder in memory and locks it. Returns its path and the open folder, or None when clear() of another
    script took it before it was locked."""
    folder = tempfile.mkdtemp(prefix=WORKPLACE, dir=memory())
    try:
        hold = grasp(folder)
    except FileNotFoundError:
        return None
    fcntl.flock(hold, fcntl.LOCK_EX)
    with contextlib.suppress(FileNotFoundError):
        if os.path.samestat(os.fstat(hold), os.stat(folder)):
            return folder, hold
    os.close(hold)
    return None


@contextlib.contextmanager
def workplace():
    """Makes a folder in memory for something that is worked on, yields its path and takes it away afterwards. It is
    locked for as long as it is used, as clear() takes away those that are not."""
    while not (claim := claimed()):
        pass
    folder, hold = claim
    try:
        yield folder
    finally:
        try:
            shutil.rmtree(folder)
        finally:
            os.close(hold)


def hush(folder):
    """Ends what gpg has started for a folder of its own."""
    # Told to end, dirmngr first waits for a server that does not answer.
    asked = run(["/usr/bin/gpg-connect-agent", "--homedir", folder, "--no-autostart", "--dirmngr", "GETINFO pid",
                 "/bye"])[1]
    for pid in re.findall(rb"(?m)^D (\d+)$", asked):
        with contextlib.suppress(ProcessLookupError):
            os.kill(int(pid), signal.SIGKILL)
    for words in (["--kill", "all"], ["--remove-socketdir"]):
        run(["/usr/bin/gpgconf", "--homedir", folder, *words])


def clear():
    """Takes away the folders of scripts that were killed, and ends what gpg has started for them."""
    with contextlib.suppress(Refused, OSError):
        for name in filter(WORKPLACES.fullmatch, os.listdir(memory())):
            path = os.path.join(memory(), name)
            # One that is in use, or that something still writes in, waits for the next time.
            with contextlib.suppress(Refused, OSError):
                hold = grasp(path)
                try:
                    if os.fstat(hold).st_uid != os.getuid():
                        continue
                    fcntl.flock(hold, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    hush(path)
                    shutil.rmtree(path)
                finally:
                    os.close(hold)


def vacant(path, replace):
    """Refuses a place where a file is already, unless that is to be replaced."""
    if not os.path.isabs(path) or "\0" in path:
        raise Refused("unwritten")
    if not replace and os.path.lexists(path):
        raise Refused("exists")


def save(path, data, replace, secret=True):
    """Saves bytes as a file, whole or not at all. It is only for the person from the start, unless it is not secret.
    Another file in its place is replaced only if that is wanted, and refused as "exists" otherwise."""
    vacant(path, replace)
    new = None
    try:
        handle, new = tempfile.mkstemp(prefix=".mgem-", dir=os.path.dirname(path))
        with open(handle, "wb") as file:
            file.write(data)
            if not secret:
                mask = os.umask(0o077)
                os.umask(mask)
                os.fchmod(handle, 0o666 & ~mask)
            file.flush()
            os.fsync(handle)
        if not replace:
            # Takes the place, or fails when somebody has it by now. Not every drive has another way.
            os.close(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600))
        os.replace(new, path)
        new = None
    except OSError as error:
        raise Refused("exists" if isinstance(error, FileExistsError) else "unwritten") from error
    finally:
        if new:
            os.unlink(new)


def shortened(text):
    """Returns a text from outside in a length that can be shown."""
    return text if len(text) <= MOST_NAME else text[:MOST_NAME] + "\u2026"


def ending(fingerprint):
    """Returns the end of a fingerprint, by which a key can be named."""
    return re.sub(r"\W", "", fingerprint)[-8:]


def typed(name, fingerprint):
    """Returns what is to be typed before a key is deleted: its name, or the end of its fingerprint when the name is
    none that can be typed."""
    return name if plain(name) and len(name) <= 60 else ending(fingerprint)


def confirm(key, words):
    """Refuses to delete a key, as an answer tells of it, unless its name or the end of its fingerprint was typed."""
    words = " ".join(words.split())
    if not words or words != key["typed"] and words.replace(" ", "").upper() != key["end"].upper():
        raise Refused("untyped")


def serve(actions):
    """Answers requests by the functions in "actions" until there are no more. A function gets what is in the request
    and returns the answer, or raises Refused."""
    # A key that is on its way to a file must not end up in what a crash leaves on the disk.
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    # The window ends it so. What it was about to write is taken away then.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    for line in sys.stdin:
        request = json.loads(line)
        try:
            answer = actions[request.pop("do")](**request)
        except Refused as refused:
            answer = {"problem": str(refused), **refused.more}
        except OSError as error:
            print(error, file=sys.stderr)
            answer = {"problem": "failed"}
        print(json.dumps(answer), flush=True)
