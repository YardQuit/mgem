# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads the lines of ~/.ssh/authorized_keys as sshd does: a key is at the beginning of a line or after one field of
options, and what follows it is a comment."""
import re

KIND = rb"(?:ssh|ecdsa|sk)-[A-Za-z0-9@.-]+"
KEY = re.compile(rb"(" + KIND + rb")[ \t]+([A-Za-z0-9+/]+=*)(?:[ \t]+(.*))?$")
# Up to a space that is not between quotes. A quote can be escaped there.
OPTIONS = re.compile(rb'((?:[^" \t]|"(?:\\"|[^"])*+")++)[ \t]+(.*)$')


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
    """Returns whether a line is empty or a comment as a whole."""
    line = line.strip(b" \t\r")
    return not line or line.startswith(b"#")


def signs(options):
    """Returns whether the options say that a key does not log in itself, but signs others that may."""
    return b"cert-authority" in re.sub(rb'"(?:\\"|[^"])*+"', b"", options).lower().split(b",")
