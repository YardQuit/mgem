#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads and saves a text file, for the editor:

    file.py read FILE        prints what is in it, and says when it is not for editing
    file.py save FILE TAG    saves the JSON text from its input, unless FILE has changed since TAG
                             was given out; with "new" only where there is no file yet, and with
                             "any" in any case

FILE is a path or a URI. The answer is a JSON object. "problem" in it is a word for what went wrong,
and "locked" one for why the text can be looked at but not changed: what cannot be written back just as
it was is not to be damaged by saving it. A file keeps its permissions, a link stays one, and when a save
fails the old text is still there."""
import json
import os
import re
import sys

from gi.repository import Gio, GLib

# Python leaves out the folder of a script with -I.
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../Files"))
sys.dont_write_bytecode = True
import saving  # noqa: E402

# Bytes in a file and letters in a line. With more, each key would take too long.
MOST = 2_000_000
LONGEST = 20_000
# Signs that a text document takes for the end of a line.
TAKEN = re.compile("[\u2029\ufdd0\ufdd1]")
FACTS = "standard::type,access::can-write,etag::value"


def answer(**words):
    json.dump(words, sys.stdout)
    sys.exit(0)


def read(file):
    try:
        facts = file.query_info(FACTS, Gio.FileQueryInfoFlags.NONE)
        if facts.get_file_type() != Gio.FileType.REGULAR:
            answer(uri=file.get_uri(), problem="kind")
        stream = file.read()
        data = b""
        # Some files say that they are empty and are not, so it is not asked how large it is.
        while len(data) <= MOST and (piece := stream.read_bytes(MOST + 1 - len(data)).get_data()):
            data += piece
    except GLib.Error as error:
        known = {Gio.IOErrorEnum.NOT_FOUND: "missing", Gio.IOErrorEnum.PERMISSION_DENIED: "denied"}
        problem = known.get(error.code, "failed") if error.matches(Gio.io_error_quark(), error.code) else "failed"
        answer(uri=file.get_uri(), problem=problem)
    if len(data) > MOST:
        answer(uri=file.get_uri(), problem="large")
    if b"\0" in data:
        answer(uri=file.get_uri(), problem="kind")
    try:
        text = data.decode()
    except UnicodeDecodeError:
        answer(uri=file.get_uri(), problem="encoding")
    ends = text.count("\r\n")
    crlf = ends > 0 and ends == text.count("\n")
    if crlf:
        text = text.replace("\r\n", "\n")
    if max(map(len, text.split("\n"))) > LONGEST:
        answer(uri=file.get_uri(), problem="lines")
    writable = not facts.has_attribute("access::can-write") or facts.get_attribute_boolean("access::can-write")
    locked = "ends" if "\r" in text else "signs" if TAKEN.search(text) else "" if writable else "denied"
    answer(uri=file.get_uri(), text=text, crlf=crlf, tag=facts.get_etag() or "any", locked=locked)


def save(file, tag):
    # Input that was cut off is no JSON, and then nothing is written.
    try:
        given = json.loads(sys.stdin.buffer.read())
        data = (given["text"].replace("\n", "\r\n") if given["crlf"] else given["text"]).encode()
    except (ValueError, KeyError):
        answer(uri=file.get_uri(), problem="failed")
    try:
        answer(uri=file.get_uri(), tag=saving.save(file, tag, data))
    except saving.NotSaved as error:
        answer(uri=file.get_uri(), problem=str(error))


if __name__ == "__main__":
    asked = Gio.File.new_for_commandline_arg(sys.argv[2])
    if sys.argv[1] == "read":
        read(asked)
    else:
        save(asked, sys.argv[3])
