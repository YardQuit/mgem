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
cannot be read, and "unusable" when no signature came out that holds, as with a key of a kind that is not known here."""
import base64
import contextlib
import hashlib
import json
import os
import re
import resource
import subprocess
import sys
import time

# Where read.py puts the other script. Python leaves out the folder of a script with -I.
sys.path.insert(0, "/run")
sys.dont_write_bytecode = True
import signatures  # noqa: E402
from signatures import openssl  # noqa: E402

CONTENT = "/run/content"
# In memory, and gone with the sandbox.
KEY, CERTIFICATE, OTHERS, ONE = "/tmp/key", "/tmp/certificate", "/tmp/others", "/tmp/another"
# What openssl says of a wrong password.
WRONG = re.compile(rb"Mac verify error|pkcs12 cipherfinal error")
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
        # The second is for a file without a sum of its own that tells it.
        if WRONG.search(done.stderr):
            raise Failed("wrong")
    raise Failed("unread")


def keep(path, text):
    """Writes a file for openssl."""
    with open(path, "w", encoding="ascii") as file:
        file.write(text)


def told(certificate):
    """Returns what matters of a certificate for the choice: its key, its owner, its issuer and its dates."""
    keep(ONE, certificate)
    lines = openssl("x509", "-in", ONE, "-noout", "-pubkey", "-subject", "-issuer", "-startdate", "-enddate",
                    "-dateopt", "iso_8601", "-nameopt", "RFC2253")[1]
    key, _, rest = lines.partition("-----END PUBLIC KEY-----\n")
    return {"key": key, **dict(line.split("=", 1) for line in rest.splitlines() if "=" in line)}


def chain(certificate, known):
    """Returns the certificates of those who issued a certificate, one after the other, as far as they are known."""
    found = []
    while True:
        keep(ONE, certificate)
        issuers = [one for one in known if one not in found and known[one]["subject"] == known[certificate]["issuer"]]
        for one in issuers:
            keep(OTHERS, one)
            # Another one can have the same name.
            if openssl("verify", "-partial_chain", "-no_check_time", "-trusted", OTHERS, ONE)[0]:
                break
        else:
            return found
        if one == certificate:
            return found
        found.append(one)
        certificate = one


def chosen(keys, certificates):
    """Puts a key, its certificate and those of its issuers where openssl is to find them, and returns the certificate
    and what is told of it. Of several it is one that is valid today, then one for signing, then the one that is valid
    the longest."""
    known = {certificate: told(certificate) for certificate in certificates}
    now, pairs = time.strftime("%Y-%m-%d %H:%M:%SZ", time.gmtime()), []
    for key in keys:
        keep(KEY, key)
        half = openssl("pkey", "-in", KEY, "-pubout")[1].partition("-----END PUBLIC KEY-----\n")[0]
        for certificate, facts in known.items():
            if half and facts["key"] == half:
                keep(ONE, certificate)
                pairs.append((facts["notBefore"] <= now <= facts["notAfter"], signatures.signing(ONE),
                              facts["notAfter"], key, certificate))
    if not pairs:
        raise Failed("nokey")
    *_, key, certificate = max(pairs)
    keep(KEY, key)
    issuers = "".join(chain(certificate, known))
    keep(OTHERS, issuers)
    keep(CERTIFICATE, certificate)
    return certificate, known[certificate]


def signed(path, password):
    """Returns the answer: the signature, and what is known of it and of the certificate."""
    certificate, facts = chosen(*unlocked(path, password))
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
            der = base64.b64decode("".join(certificate.splitlines()[1:-1]))
            return {**found, "signature": digits, "certificate": hashlib.sha256(der).hexdigest(),
                    "begins": facts["notBefore"], "ends": facts["notAfter"], "fitting": signatures.fitting()}
    raise Failed("unusable")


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
