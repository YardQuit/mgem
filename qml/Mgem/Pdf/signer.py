#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Signs with the key of one .p12 file, by openssl. read.py runs this in a sandbox, and nothing else should. It gets
nothing of a PDF but the bytes to sign, which are not looked into.

    signer.py PATH

What is to be signed is in CONTENT. Without that nothing is signed but an empty text, which tells how the certificate
does. The input is one line of JSON with the "password" of the file. The output is {"problem": ...}, or what
signatures.py tells of the signature that was made, with

    "signature"         the signature itself, in hexadecimal digits
    "certificate"       the SHA-256 of the certificate, to tell it from others
    "begins", "ends"    from when until when it is valid
    "fitting"           whether it is one for persons to sign with

The problems are "wrong" for the password, "nokey" for a file without a key and its certificate, "unread" for one that
cannot be read, and "unsigned" when no signature came out that holds."""
import base64
import contextlib
import hashlib
import json
import os
import re
import resource
import subprocess
import sys

# Where read.py puts the other script. Python leaves out the folder of a script with -I.
sys.path.insert(0, "/run")
sys.dont_write_bytecode = True
import signatures  # noqa: E402
from signatures import openssl  # noqa: E402

CONTENT = "/run/content"
# In memory, and gone with the sandbox.
KEY, CERTIFICATE, OTHERS = "/tmp/key", "/tmp/certificate", "/tmp/others"
BLOCK = re.compile(r"-----BEGIN ([A-Z ]+)-----.*?-----END \1-----\n", re.DOTALL)


class Failed(Exception):
    """There is no signature. Holds the problem."""


def unlocked(path, password):
    """Returns the keys and the certificates in the file, each as PEM."""
    # Older files are locked in ways that openssl only knows when it is asked to. That is for reading them alone.
    for older in ((), ("-legacy",)):
        done = subprocess.run(["/usr/bin/openssl", "pkcs12", "-in", path, "-noenc", "-passin", "stdin", *older],
                              input=password.encode() + b"\n", capture_output=True, check=False)
        if done.returncode == 0:
            blocks = [(found[1], found[0]) for found in BLOCK.finditer(done.stdout.decode("ascii", "replace"))]
            return [block for kind, block in blocks if kind.endswith("PRIVATE KEY")], \
                [block for kind, block in blocks if kind == "CERTIFICATE"]
        if b"Mac verify error" in done.stderr:
            raise Failed("wrong")
    raise Failed("unread")


def keep(path, text):
    """Writes a file for openssl."""
    with open(path, "w", encoding="ascii") as file:
        file.write(text)


def chosen(keys, certificates):
    """Puts a key, its certificate and the other certificates where openssl is to find them, and returns the
    certificate. Of several keys it is the first with a certificate for signing."""
    pairs = []
    for key in keys:
        keep(KEY, key)
        half = openssl("pkey", "-in", KEY, "-pubout")[1]
        for certificate in certificates:
            keep(CERTIFICATE, certificate)
            if half and openssl("x509", "-in", CERTIFICATE, "-noout", "-pubkey")[1] == half:
                named = signatures.uses(CERTIFICATE, "keyUsage")
                pairs.append((bool(named) and not named & signatures.SIGNING, len(pairs), key, certificate))
    if not pairs:
        raise Failed("nokey")
    _, _, key, certificate = min(pairs)
    keep(KEY, key)
    keep(CERTIFICATE, certificate)
    keep(OTHERS, "".join(other for other in certificates if other != certificate))
    return certificate


def signed(path, password):
    """Returns the answer: the signature, and what is known of it and of the certificate."""
    certificate = chosen(*unlocked(path, password))
    if not os.path.exists(CONTENT):
        keep(signatures.SIGNED, "")
    else:
        os.symlink(CONTENT, signatures.SIGNED)
    others = ("-certfile", OTHERS) if os.path.getsize(OTHERS) else ()
    openssl("cms", "-sign", "-binary", "-cades", "-nosmimecap", "-md", "sha256", "-in", signatures.SIGNED,
            "-signer", CERTIFICATE, "-inkey", KEY, *others, "-outform", "DER", "-out", signatures.SIGNATURE)
    os.unlink(KEY)
    with contextlib.suppress(FileNotFoundError):
        found = signatures.judged()
        if found["state"] == "unchanged":
            with open(signatures.SIGNATURE, "rb") as file:
                digits = file.read().hex()
            dates = dict(line.split("=", 1) for line in openssl(
                "x509", "-in", CERTIFICATE, "-noout", "-startdate", "-enddate", "-dateopt", "iso_8601")[1].splitlines())
            der = base64.b64decode("".join(certificate.splitlines()[1:-1]))
            return {**found, "signature": digits, "certificate": hashlib.sha256(der).hexdigest(),
                    "begins": dates["notBefore"], "ends": dates["notAfter"], "fitting": signatures.fitting()}
    raise Failed("unsigned")


def main(path):
    """Answers what the input asks."""
    # As in inside.py.
    resource.setrlimit(resource.RLIMIT_NPROC, (8, 8))
    request = json.loads(sys.stdin.buffer.readline())
    try:
        answer = signed(path, request["password"])
    except Failed as problem:
        answer = {"problem": str(problem)}
    print(json.dumps(answer))


if __name__ == "__main__":
    main(sys.argv[1])
