#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes a key that borrows a part of another, as a stranger can who has only the public key of somebody:
made_up_borrower.py FINGERPRINT FILE. The key with that fingerprint is in the key ring with its secret part. The part
for encrypting in the public key in FILE is put under it, or the whole key for logging in where that is one of SSH. It
needs a signature of the first key alone. The public key that comes of it is printed."""
import base64
import hashlib
import struct
import subprocess
import sys
import time
import urllib.parse


def packets(data):
    """Returns the packets of a key, as their kinds and contents."""
    found = []
    while data:
        size, head = data[1], 2
        if data[0] & 0x40:
            kind = data[0] & 63
            if size >= 192:
                size, head = (size - 192 << 8) + data[2] + 192, 3
        else:
            kind = data[0] >> 2 & 15
            if data[0] & 3 == 1:
                size, head = int.from_bytes(data[1:3], "big"), 3
        found.append((kind, data[head:head + size]))
        data = data[head + size:]
    return found


def packet(kind, body):
    """Returns a packet with a length of two bytes."""
    return bytes([0x80 | kind << 2 | 1]) + struct.pack(">H", len(body)) + body


def signed(grip, digest):
    """Returns the two numbers with which gpg-agent signs a digest."""
    told = subprocess.run(["gpg-connect-agent"], check=True, stdout=subprocess.PIPE,
                          input=f"SIGKEY {grip}\nSETHASH 8 {digest.hex().upper()}\nPKSIGN\n".encode()).stdout
    line = next(line[2:] for line in told.split(b"\n") if line.startswith(b"D "))
    value = urllib.parse.unquote_to_bytes(line)
    return [value.split(b"(1:" + name + b"32:")[1][:32] for name in (b"r", b"s")]


def borrowed(data):
    """Returns the part to be put under the key, and what it is for."""
    if data.startswith(b"ssh-ed25519 "):
        number = b"\x40" + base64.b64decode(data.split()[1])[-32:]
        return b"\x04" + struct.pack(">I", int(time.time())) + b"\x16\x09" \
            + bytes.fromhex("2b06010401da470f01") + struct.pack(">H", 263) + number, b"\x20"
    return next(body for kind, body in packets(data) if kind == 14), b"\x0c"


def main():
    """Prints the key."""
    fingerprint, file = sys.argv[1:]
    lines = subprocess.run(["gpg", "--batch", "--with-colons", "--with-keygrip", "--list-keys", fingerprint],
                           check=True, stdout=subprocess.PIPE, text=True).stdout.split("\n")
    grip = next(line.split(":")[9] for line in lines if line.startswith("grp"))
    own = subprocess.run(["gpg", "--batch", "--export", fingerprint], check=True, stdout=subprocess.PIPE).stdout
    first = next(body for kind, body in packets(own) if kind == 6)
    with open(file, "rb") as theirs:
        part, use = borrowed(theirs.read())
    # When it was signed, what the part is for, and by which key.
    about = b"\x05\x02" + struct.pack(">I", int(time.time())) + b"\x02\x1b" + use + b"\x16\x21\x04" \
        + bytes.fromhex(fingerprint)
    head = b"\x04\x18\x16\x08" + struct.pack(">H", len(about)) + about
    hashed = b"".join(b"\x99" + struct.pack(">H", len(body)) + body for body in (first, part)) \
        + head + b"\x04\xff" + struct.pack(">I", len(head))
    digest = hashlib.sha256(hashed).digest()
    numbers = b""
    for number in signed(grip, digest):
        number = number.lstrip(b"\0")
        numbers += struct.pack(">H", len(number) * 8 - 8 + number[0].bit_length()) + number
    sys.stdout.buffer.write(own + packet(14, part) + packet(2, head + b"\0\0" + digest[:2] + numbers))


main()
