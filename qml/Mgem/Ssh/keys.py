#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""The keys that may log in to this account by SSH, in ~/.ssh/authorized_keys.

    keys.py list          prints a JSON object: "keys", each with its "key", "kind", "bits", "print" (the
                          fingerprint), "name" and "options", "odd", the number of lines that
                          cannot be read, "more", other files that sshd may use, and the "account"
    keys.py look          prints what "list" would of the one line of a .pub file, with that "line"
    keys.py open PATH     the same for the file
    keys.py add           adds the one line of a .pub file
    keys.py remove KEY    removes the lines with this key

"look" and "add" read the line from their input, as it was typed and can be anything.

All other lines stay as they are. The file is read as sshd reads it: a key is at the beginning
of a line or after one field of options, and what follows it is a comment."""
import fcntl
import json
import os
import pwd
import re
import stat
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../Files"))
sys.dont_write_bytecode = True
from authorized import KEY, is_remark, parse  # noqa: E402

# Bytes of a file with a public key.
MOST_FILE = 100_000
folder = os.path.expanduser("~/.ssh")
# It can be a link to a file that is kept elsewhere.
place = os.path.realpath(os.path.join(folder, "authorized_keys"))


def described(options, kind, key, comment):
    """Returns what is told of a key, or None for what is none."""
    said = subprocess.run(["ssh-keygen", "-lf", "-"], input=kind + b" " + key + b"\n", capture_output=True, check=False)
    parts = said.stdout.split()
    if said.returncode != 0 or len(parts) < 2:
        return None
    return {"key": key.decode(), "kind": kind.decode(), "bits": int(parts[0]), "print": parts[1].decode(),
            "name": comment.decode(errors="replace"), "options": options.decode(errors="replace")}


def read():
    try:
        with open(place, "rb") as file:
            return file.read()
    except FileNotFoundError:
        return b""


def replace(content):
    """Puts the content in the place of the file, whole or not at all."""
    os.makedirs(os.path.dirname(place), mode=0o700, exist_ok=True)
    if os.path.exists(place) and not os.access(place, os.W_OK):
        sys.exit("The file with the keys has no right to be written")
    handle, new = tempfile.mkstemp(prefix="authorized_keys.", dir=os.path.dirname(place))
    try:
        with open(handle, "wb") as file:
            file.write(content)
            file.flush()
            os.fsync(file.fileno())
        if os.path.exists(place):
            # The rights, and the label that SELinux wants for sshd.
            shutil.copystat(place, new)
            os.utime(new)
        os.replace(new, place)
    except BaseException:
        os.unlink(new)
        raise


def show():
    keys, odd = [], 0
    for line in read().split(b"\n"):
        if is_remark(line):
            continue
        parts = parse(line)
        told = parts and described(*parts)
        if told:
            keys.append(told)
        else:
            odd += 1
    second = os.path.join(folder, "authorized_keys2")
    print(json.dumps({"keys": keys, "odd": odd, "more": os.path.exists(second) and os.path.getsize(second) > 0,
                      "account": pwd.getpwuid(os.getuid()).pw_name}))


def given():
    """Returns the line that was typed."""
    return sys.stdin.buffer.read(MOST_FILE).decode(errors="replace").removesuffix("\n")


def single(line):
    """Returns the match of KEY for the one line of a .pub file, and what is told of that key."""
    found = None if re.search(r"[\x00-\x08\x0a-\x1f\x7f]", line) else KEY.match(line.strip().encode(errors="replace"))
    told = found and described(b"", found[1], found[2], found[3] or b"")
    if not told:
        sys.exit("That is no public key")
    return found, told


def look(line):
    print(json.dumps({**single(line)[1], "line": line.strip()}))


def open_file(path):
    # Not waiting for a pipe that nobody writes to.
    with open(os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NONBLOCK), "rb") as file:
        data = file.read(MOST_FILE) if stat.S_ISREG(os.fstat(file.fileno()).st_mode) else b""
    if b"PRIVATE KEY" in data:
        sys.exit("That file has the secret part of a key. Choose the one that ends with .pub")
    lines = [line for line in data.decode(errors="replace").splitlines() if line.strip()]
    if len(lines) != 1:
        sys.exit("That file is not the public part of one key")
    look(lines[0])


def add(line):
    found, _ = single(line)
    content = read()
    if any((parse(line) or (b"", b"", b""))[2] == found[2] for line in content.split(b"\n") if not is_remark(line)):
        sys.exit("That key is there already")
    if content and not content.endswith(b"\n"):
        content += b"\n"
    replace(content + b" ".join(part for part in found.groups() if part) + b"\n")


def remove(key):
    lines = read().split(b"\n")
    kept = [line for line in lines if is_remark(line) or (parse(line) or (b"", b"", b""))[2] != key.encode()]
    if len(kept) == len(lines):
        sys.exit("That key is not there")
    replace(b"\n".join(kept))


try:
    if sys.argv[1] == "list":
        show()
    elif sys.argv[1] == "look":
        look(given())
    elif sys.argv[1] == "open":
        open_file(sys.argv[2])
    else:
        os.makedirs(folder, mode=0o700, exist_ok=True)
        # Two changes at once would lose one.
        lock = os.open(folder, os.O_RDONLY | os.O_DIRECTORY)
        fcntl.flock(lock, fcntl.LOCK_EX)
        if sys.argv[1] == "add":
            add(given())
        else:
            remove(sys.argv[2])
except OSError as error:
    sys.exit(f"The file with the keys cannot be used: {error.strerror}")
