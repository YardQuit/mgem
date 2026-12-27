#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""The keys that may log in to this account by SSH, in ~/.ssh/authorized_keys.

    keys.py list          prints a JSON object: "keys", each with its "key", "kind", "print" (the
                          fingerprint), "name" and "options", "odd", the number of lines that
                          cannot be read, and "more", other files that sshd may use
    keys.py add LINE      adds the one line of a .pub file
    keys.py remove KEY    removes the lines with this key

All other lines stay as they are. The file is read as sshd reads it: a key is at the beginning
of a line or after one field of options, and what follows it is a comment."""
import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

KIND = rb"(?:ssh|ecdsa|sk)-[A-Za-z0-9@.-]+"
KEY = re.compile(rb"(" + KIND + rb")[ \t]+([A-Za-z0-9+/]+=*)(?:[ \t]+(.*))?$")
# Up to a space that is not between quotes. A quote can be escaped there.
OPTIONS = re.compile(rb'((?:[^" \t]|"(?:\\"|[^"])*+")++)[ \t]+(.*)$')

folder = os.path.expanduser("~/.ssh")
# It can be a link to a file that is kept elsewhere.
place = os.path.realpath(os.path.join(folder, "authorized_keys"))


def fingerprint(kind, key):
    """Returns the fingerprint as OpenSSH writes it, or an empty text for what is no key."""
    said = subprocess.run(["ssh-keygen", "-lf", "-"], input=kind + b" " + key + b"\n", capture_output=True, check=False)
    parts = said.stdout.split()
    return parts[1].decode() if said.returncode == 0 and len(parts) > 1 else ""


def parse(line):
    """Returns the options, kind, key and comment of a line, or None."""
    line = line.strip(b" \t\r")
    options = b""
    found = KEY.match(line)
    if not found:
        split = OPTIONS.match(line)
        if not split:
            return None
        options = split[1]
        found = KEY.match(split[2])
    return (options, found[1], found[2], (found[3] or b"").strip()) if found else None


def is_remark(line):
    line = line.strip(b" \t\r")
    return not line or line.startswith(b"#")


def read():
    try:
        with open(place, "rb") as file:
            return file.read()
    except FileNotFoundError:
        return b""


def replace(content):
    """Puts the content in the place of the file, whole or not at all."""
    os.makedirs(os.path.dirname(place), mode=0o700, exist_ok=True)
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
        mark = parts and fingerprint(parts[1], parts[2])
        if not mark:
            odd += 1
            continue
        options, kind, key, comment = (part.decode(errors="replace") for part in parts)
        keys.append({"key": key, "kind": kind, "print": mark, "name": comment, "options": options})
    second = os.path.join(folder, "authorized_keys2")
    print(json.dumps({"keys": keys, "odd": odd, "more": os.path.exists(second) and os.path.getsize(second) > 0}))


def add(line):
    found = None if re.search(r"[\x00-\x08\x0a-\x1f\x7f]", line) else KEY.match(line.strip().encode())
    if not found or not fingerprint(found[1], found[2]):
        sys.exit("That is no public key")
    content = read()
    if any(parts and parts[2] == found[2] for parts in map(parse, content.split(b"\n"))):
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
    else:
        os.makedirs(folder, mode=0o700, exist_ok=True)
        # Two changes at once would lose one.
        lock = os.open(folder, os.O_RDONLY | os.O_DIRECTORY)
        fcntl.flock(lock, fcntl.LOCK_EX)
        {"add": add, "remove": remove}[sys.argv[1]](sys.argv[2])
except OSError as error:
    sys.exit(f"The file with the keys cannot be used: {error.strerror}")
