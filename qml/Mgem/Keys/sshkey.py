#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""What ssh-keygen tells of the key in a file.

ssh-keygen takes a question for a password that is not answered for an empty one, and would then leave a key without.
So nothing here lets it ask the person: it gets the passwords that were given already, by askpass.sh, and what it
writes is looked at before it is used.

Started as a program it reads a key that came from outside. ssh.py does so in a sandbox. The request is a JSON object
with the "data" of the file in base64, and the answer is what inside() returns, or a "problem"."""
import base64
import contextlib
import json
import os
import re
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from keeping import PATIENCE, Refused, run, seen  # noqa: E402

KEYGEN = "/usr/bin/ssh-keygen"
# Bytes of a file with a key.
MOST_KEY = 100_000
SECRET = re.compile(rb"(?m)^-----BEGIN (?:([A-Z0-9]+) )?(?:ENCRYPTED )?PRIVATE KEY-----")
KIND = r"(?:ssh|ecdsa|sk)-[A-Za-z0-9@.-]{1,80}"
PUBLIC = re.compile(rf"[ \t]*({KIND})[ \t]+([A-Za-z0-9+/]{{16,}}={{0,2}})(?:[ \t]+(.*))?")
CERTIFICATE = "-cert-v01@openssh.com"
# A file with one key and nothing beside it. ssh-keygen reads the first key and passes over all else.
ALONE = re.compile(rb"\s*-----BEGIN ([A-Z0-9 ]+)-----(?:(?!-----).)*-----END \1-----\s*", re.DOTALL)
MAKES = {"RSA": "RSA {}", "ECDSA": "ECDSA {}", "ED25519": "Ed25519", "ECDSA-SK": "ECDSA", "ED25519-SK": "Ed25519"}
# Bits below which RSA is weak.
FEWEST_BITS = 2048


def tool(*words, given=b"", passwords=(), files=(), patience=PATIENCE):
    """Runs a program of OpenSSH, and returns its exit code, what it printed and what it complained of. Each time that
    it asks for a password it gets the next of those that are given. It also gets the open files that are named by their
    numbers."""
    said = []
    reading, writing = os.pipe()
    try:
        with open(writing, "wb") as file:
            file.write(b"".join(password + b"\n" for password in passwords))
        code, output = run(words, given, patience, lambda line, told: said.append(line), (reading, *files), {
            "SSH_ASKPASS": os.path.join(HERE, "askpass.sh"), "SSH_ASKPASS_REQUIRE": "force",
            "MGEM_PASSWORDS": str(reading)})
    finally:
        os.close(reading)
    return code, output.decode(errors="replace"), "\n".join(said)


@contextlib.contextmanager
def lent(data):
    """Yields a place where a program finds the bytes of a secret key, and the open files that it needs for that. They
    are in memory without a name, so that nothing stays however this ends. ssh-keygen can also write there."""
    if not os.path.isdir("/proc/self/fd"):
        # In the sandbox, whose files are in memory and end with it.
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "key")
            with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as file:
                file.write(data)
            yield path, ()
        return
    with open(os.memfd_create("key"), "wb") as file:
        # ssh-keygen refuses a key that others can read.
        os.fchmod(file.fileno(), 0o600)
        file.write(data)
        file.flush()
        yield f"/proc/self/fd/{file.fileno()}", (file.fileno(),)


class Public:
    """The public part of a key: its "kind" as SSH names it, its "blob", the key itself in base64, and its "comment",
    of which only the letters that can be seen are kept."""

    def __init__(self, kind, blob, comment=""):
        self.kind, self.blob, self.comment = kind, blob, " ".join(seen(comment).split())

    @property
    def line(self):
        """The one line of its file, without the end of the line."""
        return " ".join(filter(None, (self.kind, self.blob, self.comment)))

    @property
    def certificate(self):
        """Whether it is not a key but what an issuer says of one."""
        return self.kind.endswith(CERTIFICATE)

    @property
    def hardware(self):
        """Whether its secret part is in a security key."""
        return self.kind.startswith("sk-")

    def told(self):
        """Returns how it is told of: its "make", its "print" and whether it is "weak"."""
        code, output, _ = tool(KEYGEN, "-l", "-E", "sha256", "-f", "-", given=f"{self.kind} {self.blob}\n".encode())
        found = re.match(r"(\d+) (SHA256:[A-Za-z0-9+/]{43}) .*\(([A-Z0-9-]+)\)\s*$", output)
        if code != 0 or not found:
            # OpenSSH does not read keys of the kind DSA any more.
            old = self.kind.startswith("ssh-dss")
            return {"make": "DSA" if old else "", "print": "", "weak": old}
        bits, kind = int(found[1]), found[3].removesuffix("-CERT")
        return {"make": MAKES.get(kind, kind).format(bits), "print": found[2],
                "weak": kind == "RSA" and bits < FEWEST_BITS}


def public(data):
    """Returns the Public that the text of a file has, or None. As ssh does, it takes the first line with a key."""
    found = filter(None, map(PUBLIC.fullmatch, data.decode(errors="replace").replace("\r", "").split("\n")))
    first = next(found, None)
    return Public(first[1], first[2], first[3] or "") if first else None


def opened(data, password=b""):
    """Returns the Public of a secret key when this password opens it, or None. What is no key is refused."""
    with lent(data) as (path, files):
        code, output, said = tool(KEYGEN, "-y", *(() if password else ("-P", "")), "-f", path, files=files,
                                  passwords=[password] if password else [])
    if code == 0 and (found := public(output.encode())):
        return found
    if "incorrect passphrase" in said:
        return None
    raise Refused("unreadable")


def outside(data):
    """Returns the Public that a secret key shows without its password, or None. Those of the old form show nothing."""
    with lent(data) as (path, files):
        output = tool(KEYGEN, "-e", "-m", "RFC4716", "-f", path, files=files)[1]
    found = re.search(r"(?m)^-+ BEGIN SSH2 PUBLIC KEY -+\n(?:.*:.*\n)*((?:[A-Za-z0-9+/]+={0,2}\n)+)-+ END", output)
    if not found:
        return None
    blob = found[1].replace("\n", "")
    # It begins with the name of its kind, after four bytes for the length of that.
    start = base64.b64decode(blob[:200])
    return public(start[4:4 + int.from_bytes(start[:4])] + b" " + blob.encode())


def examined(data):
    """Returns what the bytes of a file with a secret key hold: the Public of the key, or None when it does not say
    which key it is before it is opened; whether it has a password; and whether it is alone in the file. Only the file
    itself is asked. A public file that lies beside it can be that of another key."""
    if SECRET.search(data)[1] == b"DSA":
        raise Refused("unreadable")
    found = opened(data)
    return found or outside(data), not found, bool(ALONE.fullmatch(data))


def inside(data):
    """Returns what is known of the secret key in the bytes of a file: its public "line", or an empty text, whether it
    is "locked", and what told() returns. A file with more than one key in it is refused."""
    if not SECRET.search(data):
        raise Refused("public" if public(data) else "keyless")
    found, locked, alone = examined(data)
    if not alone:
        raise Refused("crowded")
    return {"line": found.line if found else "", "locked": locked,
            **(found.told() if found else {"make": "", "print": "", "weak": False})}


if __name__ == "__main__":
    try:
        answer = inside(base64.b64decode(json.loads(sys.stdin.readline())["data"]))
    except Refused as refused:
        answer = {"problem": str(refused)}
    print(json.dumps(answer))
