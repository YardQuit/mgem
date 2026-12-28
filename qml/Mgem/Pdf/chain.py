# SPDX-License-Identifier: GPL-3.0-or-later
"""Finds the tables of the objects of a PDF in its bytes, one after the other from the end of the file. qpdf tells
nothing of an older table that a newer one has written over, and other programs can read it all the same. What can be
read in more than one way is Unclear here, and not guessed at."""
import re

SPACE = rb"(?:[\0\t\n\f\r ]|%[^\r\n]*+)"
LEADS = re.compile(rb"startxref\s+(\d+)")
# A table with its rows, and an object.
ROWS = re.compile(rb"xref(?:[\0\t\n\f\r ]++\d++[\0\t\n\f\r ]++\d++(?:[\0\t\n\f\r ]++[nf])?)*+[\0\t\n\f\r ]*+trailer")
OBJECT = re.compile(rb"\d++" + SPACE + rb"++\d++" + SPACE + rb"++obj")
# What a value can be, but for those that have others in them. A reference is told before a number.
SIMPLE = re.compile(rb"(?P<other>\d++" + SPACE + rb"++\d++" + SPACE + rb"++R(?![^\0\t\n\f\r ()<>\[\]{}/%])"
                    rb"|<[0-9A-Fa-f\0\t\n\f\r ]*+>|true|false|null)|(?P<number>[-+]?(?:\d++\.?\d*+|\.\d++))"
                    rb"|/(?P<name>[^\0\t\n\f\r ()<>\[\]{}/%]*+)")
# A text in brackets, one part after the other.
TEXT = re.compile(rb"[^()\\]++|\\.|(?P<open>\()|(?P<close>\))", re.DOTALL)
STREAM = re.compile(SPACE + rb"*+stream(?:\r\n|\n|\r)")
MOST_TABLES, MOST_DEPTH = 10_000, 50


class Unclear(Exception):
    """The bytes are not written as they are to be."""


def past(data, at):
    """Returns the place of what comes after spaces and remarks."""
    return re.compile(SPACE + rb"*+").match(data, at).end()


def value(data, at, depth=0):
    """Returns the value that is written at a place, and where it ends: a dictionary by the names of its keys, a number
    or a name. Anything else is None, as nothing here depends on it."""
    at = past(data, at)
    if depth > MOST_DEPTH:
        raise Unclear
    if data[at:at + 2] == b"<<":
        found, at = {}, past(data, at + 2)
        while data[at:at + 2] != b">>":
            key, at = value(data, at, depth + 1)
            # Of two under one key each program takes the one it likes.
            if not isinstance(key, bytes) or key in found:
                raise Unclear
            found[key], at = value(data, at, depth + 1)
            at = past(data, at)
        return found, at + 2
    if data[at:at + 1] == b"[":
        at = past(data, at + 1)
        while data[at:at + 1] != b"]":
            at = past(data, value(data, at, depth + 1)[1])
        return None, at + 1
    if data[at:at + 1] == b"(":
        at, within = at + 1, 1
        while within:
            part = TEXT.match(data, at)
            if not part:
                raise Unclear
            at, within = part.end(), within + bool(part["open"]) - bool(part["close"])
        return None, at
    simple = SIMPLE.match(data, at)
    if not simple:
        raise Unclear
    if simple["name"] is not None:
        # Any letter of a name can be written as a number.
        return re.sub(rb"#([0-9A-Fa-f]{2})", lambda one: bytes([int(one[1], 16)]), simple["name"]), simple.end()
    number = simple["number"]
    return (int(number) if number and number.isdigit() else None), simple.end()


def stream(data, place, length=None):
    """Returns the dictionary of the object that is a stream at a place, and where its data ends. The length is what the
    dictionary has, or this one."""
    head = OBJECT.match(data, past(data, place))
    if not head:
        raise Unclear
    means, at = value(data, head.end())
    begins = STREAM.match(data, at)
    length = means.get(b"Length") if length is None and isinstance(means, dict) else length
    if not begins or not isinstance(length, int):
        raise Unclear
    return means, begins.end() + length


def tables(data):
    """Returns where each table of a document begins and ends, from the last one to those that it leads to."""
    leads = LEADS.findall(data, max(0, len(data) - 2000))
    todo, found = [int(leads[-1])] if leads else [], {}
    while todo:
        place = todo.pop()
        if place in found:
            continue
        rows = ROWS.match(data, past(data, place))
        if rows:
            means, end = value(data, rows.end())
        else:
            means, end = stream(data, place)
        if not isinstance(means, dict) or not rows and means.get(b"Type") != b"XRef" or len(found) == MOST_TABLES:
            raise Unclear
        found[place] = end
        for key in (b"Prev", b"XRefStm"):
            # Some programs write 0 when there is no other table.
            if means.get(key, 0) != 0:
                if not isinstance(means[key], int):
                    raise Unclear
                todo.append(means[key])
    if not found:
        raise Unclear
    return list(found.items())
