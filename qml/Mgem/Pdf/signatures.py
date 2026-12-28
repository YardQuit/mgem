#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the signatures of one PDF with openssl. read.py runs this in a sandbox, and nothing else should.

    signatures.py PATH

The input is one line of JSON with "ranges", a list of [start, length, start, length] with the two parts of the file
that a signature was made for. The signature itself is what stands between them, in hexadecimal digits. Nothing else of
the PDF is read here. The output is {"signatures": [...]}, with one for each range:

    "state"   "unchanged" when the two parts are as they were signed, "altered" when they or the signature are not, and
              "unchecked" when that cannot be told, as with a method that is no longer safe
    "trust"   "trusted" when the certificate comes from an issuer in ISSUERS, "expired" when it did and is not valid
              today, and otherwise "unknown"
    "signer", "issuer"   the names in the certificate, by the short names of their kinds, such as CN and O

The last three are given only with "unchanged". What takes too long is "unchecked"."""
import glob
import json
import os
import resource
import subprocess
import sys
import time

# The certificates of the issuers that this computer trusts.
ISSUERS = "/run/issuers.pem"
SIGNED, SIGNATURE, SIGNER = "/tmp/signed", "/tmp/signature", "/tmp/signer"
# All certificates in the signature, and one of them.
ALL, ONE = "/tmp/all", "/tmp/one"
# Seconds after which no further signature is looked at, and certificates in one.
PATIENCE = 12
MOST_CERTIFICATES = 20
# The digests that nobody can make a second document for: SHA-2 and SHA-3 with 256 bits or more, as in the signature.
SAFE = {bytes.fromhex("6086480165030402" + last) for last in ("01", "02", "03", "08", "09", "0a")}
# What a certificate can be for if it names its uses: mail, documents (also as Adobe and Microsoft call it), or
# anything. One for a web site is none for a person.
USES = {"E-mail Protection", "1.3.6.1.5.5.7.3.36", "1.2.840.113583.1.1.5", "1.3.6.1.4.1.311.10.3.12",
        "Any Extended Key Usage"}
# What the key of a signer can be for.
SIGNING = {"Digital Signature", "Non Repudiation"}


def openssl(*words):
    """Runs openssl and returns whether it was content, its output and its complaints."""
    done = subprocess.run(["/usr/bin/openssl", *words], stdin=subprocess.DEVNULL, capture_output=True, check=False)
    return done.returncode == 0, done.stdout.decode("utf-8", "replace"), done.stderr.decode("utf-8", "replace")


def verify(*words):
    """Has openssl compare the signature with what was signed."""
    return openssl("cms", "-verify", "-binary", "-inform", "DER", "-in", SIGNATURE, "-content", SIGNED,
                   "-out", "/dev/null", "-no-CApath", "-no-CAstore", *words)


def parts(data):
    """Returns the values within a value of ASN.1, each as its tag and what is in it."""
    found, at = [], 0
    while at < len(data):
        tag, size = data[at], data[at + 1]
        at += 2
        if size > 127:
            wide = size - 128
            size = int.from_bytes(data[at:at + wide], "big")
            at += wide
        found.append((tag, data[at:at + size]))
        at += size
    return found


def digests(signature):
    """Returns the digest that each signer in a signature has used. It has to be DER, where all lengths are told."""
    content = parts(parts(signature)[0][1])[1][1]
    signers = parts(parts(content)[0][1])[-1][1]
    return [parts(parts(signer)[2][1])[0][1] for _, signer in parts(signers)]


def names(kind):
    """Returns the names in the certificate of the signer, of its "subject" or its "issuer"."""
    _, lines, _ = openssl("x509", "-in", SIGNER, "-noout", "-" + kind, "-nameopt", "utf8,esc_ctrl,sep_multiline,sname")
    found = {}
    # Not splitlines(), which also takes letters within a name for the end of a line.
    for line in lines.split("\n")[1:]:
        key, _, value = line.strip().partition("=")
        found.setdefault(key, value)
    return found


def uses(certificate, kind):
    """Returns the uses that a certificate names for itself, or for its key, or nothing when it names none."""
    _, lines, _ = openssl("x509", "-in", certificate, "-noout", "-ext", kind)
    return {use.strip() for line in lines.split("\n")[1:] for use in line.split(",")} - {""}


def meant(certificate):
    """Returns whether a certificate is for persons, as far as it says what it is for."""
    named = uses(certificate, "extendedKeyUsage")
    return not named or bool(named & USES)


def signing(certificate):
    """Returns whether a certificate is for persons and its key one to sign with."""
    named = uses(certificate, "keyUsage")
    return meant(certificate) and (not named or bool(named & SIGNING))


def fitting():
    """Returns whether the certificates in the signature, the signer's and those of issuers, are for persons."""
    with open(ALL, encoding="ascii") as file:
        every = [part for part in file.read().split("-----BEGIN CERTIFICATE-----") if "END CERTIFICATE" in part]
    if len(every) > MOST_CERTIFICATES:
        return False
    for part in every:
        with open(ONE, "w", encoding="ascii") as file:
            file.write("-----BEGIN CERTIFICATE-----" + part)
        if not meant(ONE):
            return False
    return signing(SIGNER)


def trust():
    """Returns how far the certificate of the signer is to be believed."""
    # openssl's own check of the purpose knows mail only.
    if not fitting():
        return "unknown"
    known = ("-CAfile", ISSUERS, "-purpose", "any", "-auth_level", "2")
    return "trusted" if verify(*known)[0] else "expired" if verify(*known, "-no_check_time")[0] else "unknown"


def checked(path, signed):
    """Returns what is found of the signature for these parts of the file."""
    # Nothing of the signature before is to be taken for one of this.
    for left in glob.glob("/tmp/sign*") + glob.glob(ALL):
        os.unlink(left)
    first, length, second, rest = signed
    with open(path, "rb") as file, open(SIGNED, "wb") as copy:
        for start, size in ((first, length), (second, rest)):
            file.seek(start)
            while size and (data := file.read(min(size, 1 << 20))):
                copy.write(data)
                size -= len(data)
        file.seek(length)
        digits = file.read(second - length).strip(b"<>").decode("ascii")
    with open(SIGNATURE, "wb") as file:
        file.write(bytes.fromhex(digits))
    return judged()


def judged():
    """Returns what is found of the signature in SIGNATURE for what is in SIGNED."""
    # Some programs write lengths in a way that only openssl reads here.
    openssl("cms", "-cmsout", "-inform", "DER", "-in", SIGNATURE, "-outform", "DER", "-out", SIGNATURE + ".der")
    try:
        with open(SIGNATURE + ".der", "rb") as file:
            used = digests(file.read())
    except (IndexError, OSError):
        used = []
    # A PDF has one signer to a signature.
    if len(used) != 1 or used[0] not in SAFE:
        return {"state": "unchecked"}
    same, _, complaints = verify("-noverify", "-signer", SIGNER, "-certsout", ALL)
    if not same:
        return {"state": "altered" if ":CMS routines:" in complaints and ":verification failure:" in complaints
                else "unchecked"}
    return {"state": "unchanged", "trust": trust(), "signer": names("subject"), "issuer": names("issuer")}


def main(path):
    """Answers what the input asks."""
    # As in inside.py.
    resource.setrlimit(resource.RLIMIT_NPROC, (8, 8))
    request = json.loads(sys.stdin.buffer.readline())
    until = time.monotonic() + PATIENCE
    # The newest first, as they matter most.
    found = [checked(path, signed) if time.monotonic() < until else {"state": "unchecked"}
             for signed in reversed(request["ranges"])]
    print(json.dumps({"signatures": found[::-1]}))


if __name__ == "__main__":
    main(sys.argv[1])
