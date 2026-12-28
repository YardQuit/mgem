#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Tells what qpdf finds in one PDF with signatures. signing.py and signed.py run this in a sandbox, and nothing else
should.

    proof.py PATH

The input is one line of JSON with the "password" of the PDF or null, and one of these. The output is
{"holds": true}, or false.

    "digits": [[start, end], ...]
        the places in the file where the digits of its signatures are. It holds when they are nothing but that. Nobody
        signs the digits, and a document can be made so that they are a part of a picture as well
    "added": {"size": 8000, "page": 0, "signature": 8123, "range": [0, 8300, 9000, 500], "look": 9100,
              "area": [...], "turn": 0}
        what was added for a signature to a document of that size, which is in OLD. It holds when it is no more than
        the signature, its field, that field in the form and on that page, and how it looks. The signature and its look
        are known: they are to be the objects whose texts begin at these places. "look", "area" and "turn" are null for
        one that is not seen"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys

# Where the other scripts are put. Python leaves out the folder of a script with -I.
sys.path.insert(0, "/run")
sys.dont_write_bytecode = True
from append import SETTLED, on_page  # noqa: E402
from rewrite import DATA, REFERENCE, Document, Repaired, begun, qpdf  # noqa: E402

OLD, COPY = "/run/old.pdf", "/tmp/copy.pdf"
# What qpdf complains of when a stream does not end where it says. Other programs could read further.
ENDLESS = re.compile(rb"endstream|stream length|stream data|/Length")
# Where an object is, as qpdf tells it.
PLACE = re.compile(r"(\d+)/(\d+): (?:uncompressed; offset = (\d+)|compressed; (stream = \d+, index = \d+))")
BEGINS = re.compile(rb"\d+ \d+ obj\n")
# What the end of a file says of its table, which is another one for each part.
OF_TABLE = {"/Size", "/Prev", "/ID", "/Type", "/W", "/Index", "/Length", "/Filter", "/DecodeParms", "/XRefStm"}


def without_digits(value):
    """Returns a value of the JSON without the digits of signatures."""
    if isinstance(value, list):
        return [without_digits(one) for one in value]
    if isinstance(value, dict):
        return {key: without_digits(one) for key, one in value.items()
                if key != "/Contents" or "/ByteRange" not in value}
    return value


def content(source, places, digit):
    """Returns all that is in the document, but for the digits of its signatures, when each of these is the same."""
    with open(COPY, "r+b") as file:
        for start, end in places:
            file.seek(start + 1)
            file.write(digit * (end - start - 2))
    os.mkdir(DATA)
    told = qpdf(COPY, *source[1:], "--json=2", "--json-key=qpdf", "--json-stream-data=file", "--decode-level=none",
                f"--json-stream-prefix={DATA}/part", stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if ENDLESS.search(told.stderr):
        return None
    parts = {}
    for entry in os.scandir(DATA):
        with open(entry.path, "rb") as file:
            parts[entry.name] = hashlib.file_digest(file, "sha256").digest()
    shutil.rmtree(DATA)
    return parts, without_digits(json.loads(told.stdout))


def alone(path, source, places):
    """Returns whether digits are nothing but those of signatures."""
    shutil.copyfile(path, COPY)
    first = content(source, places, b"0")
    return first is not None and first == content(source, places, b"7")


def places(path):
    """Returns where each object is in a file: its place, or a text for one that is packed into another."""
    lines = qpdf(path, "--show-xref", stdout=subprocess.PIPE).stdout.decode().splitlines()
    found = [PLACE.fullmatch(line) for line in lines]
    return {f"{one[1]} {one[2]} R": int(one[3]) if one[3] else one[4] for one in found}


def grown(old, new, holder, key):
    """Returns the last entry of an array in a dictionary if the array is the old one with that after it, and None
    otherwise. The holder is the dictionary in the old document and in the new one."""
    before, after = old.row(holder[0].get(key)), new.row(holder[1].get(key))
    return after[-1] if after and after[:-1] == before else None


def without(value, *keys):
    """Returns a dictionary without these keys."""
    return {key: one for key, one in value.items() if key not in keys}


def begins(path, place):
    """Returns where the text of the object begins that is at a place in the file."""
    with open(path, "rb") as file:
        file.seek(place)
        head = BEGINS.match(file.read(40))
    return place + head.end() if head else None


def expected(path, facts):
    """Returns whether what was added is no more than what is to be there."""
    old, new = Document([OLD], mended=False), Document([path], mended=False)
    was, now = places(OLD), places(path)
    changed = {name for name in now if now[name] != was.get(name)}
    if was.keys() - now.keys() or old.pages != new.pages \
            or any(not isinstance(now[name], int) or now[name] < facts["size"] for name in changed) \
            or without(old.trailer, *OF_TABLE) != without(new.trailer, *OF_TABLE) \
            or old.row(old.trailer.get("/ID"))[:1] != new.row(new.trailer.get("/ID"))[:1]:
        return False
    root, page = old.trailer["/Root"], old.pages[facts["page"]]
    catalogs, sheets = ([document.table(name) for document in (old, new)] for name in (root, page))
    forms = [document.table(catalog.get("/AcroForm")) for document, catalog in zip((old, new), catalogs)]
    flags = old.value(forms[0].get("/SigFlags"))
    field = grown(old, new, forms, "/Fields")
    if without(catalogs[0], "/AcroForm") != without(catalogs[1], "/AcroForm") \
            or without(forms[0], "/Fields", "/SigFlags") != without(forms[1], "/Fields", "/SigFlags") \
            or forms[1].get("/SigFlags") != (flags if isinstance(flags, int) else 0) | 3 \
            or without(sheets[0], "/Annots") != without(sheets[1], "/Annots") \
            or field is None or grown(old, new, sheets, "/Annots") != field:
        return False
    widget = new.table(field)
    signature, look = widget.get("/V"), new.table(widget.get("/AP")).get("/N")
    fresh = [field, signature] + ([look] if facts["area"] else [])
    # The table can be an object as well.
    tables = [name for name in changed if new.table(name).get("/Type") == "/XRef" and "stream" in new.objects[name]]
    holders = [root, page, *(name for name in (catalogs[1].get("/AcroForm"), forms[1].get("/Fields"),
                                               sheets[1].get("/Annots"))
                             if isinstance(name, str) and REFERENCE.fullmatch(name))]
    if changed - was.keys() != {*fresh, *tables} or len(tables) > 1 or len({*fresh}) != len(fresh) \
            or not changed & was.keys() <= {*holders}:
        return False
    turn, area = on_page(old, page, facts["area"]) if facts["area"] else (None, [0, 0, 0, 0])
    titles = {old.value(old.table(name).get("/T")) if isinstance(old.table(name).get("/T"), str) else None
              for name in old.objects}
    wanted = {"/Type": "/Annot", "/Subtype": "/Widget", "/FT": "/Sig", "/V": signature, "/P": page, "/F": SETTLED,
              **({"/AP": {"/N": look}} if facts["area"] else {})}
    return without(widget, "/T", "/Rect") == wanted and turn == facts["turn"] \
        and isinstance(widget.get("/T"), str) and widget["/T"] not in titles \
        and len(widget["/Rect"]) == 4 and all(abs(one - two) < 0.01 for one, two in zip(widget["/Rect"], area)) \
        and begins(path, now[signature]) == facts["signature"] \
        and new.table(signature).get("/ByteRange") == facts["range"] \
        and (look is None or begins(path, now[look]) == facts["look"])


def main(path):
    """Answers what the input asks."""
    request, source = begun(path)
    try:
        holds = alone(path, source, request["digits"]) if "digits" in request else expected(path, request["added"])
    except Repaired:
        holds = False
    print(json.dumps({"holds": holds}))


if __name__ == "__main__":
    main(sys.argv[1])
