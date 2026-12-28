#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes what is to be added to the end of one PDF for a signature. signing.py runs this in a sandbox, and nothing else
should. It sees nothing of the key or the certificate.

    append.py PATH

The input is one line of JSON with the "password" of the PDF or null. Alone it asks whether a signature can be added,
with the "ends" of the older signatures: the places in the file up to which they are for. The output is
{"problem": ..., "noteless": false, "unseen": ...}. The problem is null, "locked" for a PDF with a password or limits,
"forbidden" when these, or someone who has signed it before, do not allow any more signatures, or "damaged" when it is
not written as it is to be, so that other programs could read something else. It is "noteless" when someone who signed
it allows no notes and marks besides. What is "unseen" is as rewrite.py tells it.

With "signature", the text of the object of the signature, the output is the added part itself. The signature is then in
a field of its own on the "page" with that number. With an "area" of the page, in points from the upper left corner as
it is seen, it is seen there. How it looks is one of the "looks", the texts of an object for a page that is turned by 0,
90, 180 or 270 degrees."""
import decimal
import json
import os
import re
import secrets
import shutil
import sys

# Where signing.py puts the other scripts. Python leaves out the folder of a script with -I.
sys.path.insert(0, "/run")
sys.dont_write_bytecode = True
from chain import LEADS  # noqa: E402
from rewrite import REFERENCE, Document, Repaired, begun, facts, tables, unseen  # noqa: E402

# Letters of a name that need no other form.
PLAIN = re.compile(rb"[!\"$&'*+,\-.0-9:;=?@A-Z\\^_`a-z|~]")
# What a widget is that is printed and cannot be moved.
SETTLED = 4 | 128
# How many bytes a file has at least for each object. qpdf leaves out all with a number that is too high for that, so
# that what is added after such a number would be lost.
LEAST = 3
# A document as it was when someone signed it.
EARLIER = "/tmp/earlier.pdf"


def allowed(document):
    """Returns what those who signed a document allow after that, as the standard counts it: 1 for nothing, 2 for forms
    and signatures, and 3 for notes too."""
    rules, limits = [], [3]
    for entry in document.objects.values():
        for one in tables(entry.get("value")):
            if document.value(one.get("/TransformMethod")) == "/DocMDP":
                rules.append(document.table(one.get("/TransformParams")).get("/P", 2))
            # A lock of a field goes for the document once the field is signed.
            if "/Lock" in one and document.value(document.trait(one, "/V")) is not None:
                rules.append(document.table(one["/Lock"]).get("/P", 3))
    for rule in map(document.value, rules):
        # What makes no sense is not taken for leave.
        limits.append(rule if rule in (2, 3) else 1)
    return min(limits)


def verdict(path, source, ends):
    """Returns the answer to whether a signature can be added."""
    lock = facts(source, "--json-key=encrypt")["encrypt"]
    if lock["encrypted"]:
        may = lock["capabilities"]
        return {"problem": "locked" if may["modifyother"] and may["modifyannotations"] else "forbidden"}
    try:
        document = Document(source, mended=False)
    except Repaired:
        return {"problem": "damaged"}
    size = document.value(document.trailer.get("/Size"))
    if isinstance(size, int) and size > os.path.getsize(path) // LEAST:
        return {"problem": "damaged"}
    limits = [allowed(document)]
    for end in ends:
        # A later part can have written over a rule. It holds all the same.
        with open(path, "rb") as file, open(EARLIER, "wb") as copy:
            shutil.copyfileobj(file, copy)
            copy.truncate(end)
        limits.append(allowed(Document([EARLIER])))
    if min(limits) == 1:
        return {"problem": "forbidden"}
    return {"problem": None, "noteless": min(limits) == 2, "unseen": unseen(source, document)}


def written(value):
    """Returns a value of qpdf's JSON as it is written in a PDF."""
    if value is None or isinstance(value, bool):
        return {None: "null", True: "true", False: "false"}[value]
    if isinstance(value, (int, float)):
        # Never with an exponent.
        return format(decimal.Decimal(repr(value)), "f")
    if isinstance(value, list):
        return "[" + " ".join(map(written, value)) + "]"
    if isinstance(value, dict):
        return "<< " + " ".join(f"{written(key)} {written(one)}" for key, one in value.items()) + " >>"
    if REFERENCE.fullmatch(value):
        return value
    if value.startswith("n:/"):
        return value[2:]
    if value.startswith("/"):
        return "/" + "".join(chr(byte) if PLAIN.match(bytes([byte])) else f"#{byte:02x}" for byte in value[1:].encode())
    kind, _, words = value.partition(":")
    if kind == "b":
        return f"<{words}>"
    return f"<{(words.encode() if words.isascii() else ('\ufeff' + words).encode('utf-16-be')).hex()}>"


def on_page(document, page, area):
    """Returns how far a page is turned, and an area as it is seen on it by its corners in the page itself."""
    def box(key):
        sides = [document.value(side) for side in document.row(document.trait(page, key))]
        return [*map(min, sides[:2], sides[2:]), *map(max, sides[:2], sides[2:])] if len(sides) == 4 else None

    whole = box("/MediaBox") or [0, 0, 612, 792]
    part = box("/CropBox") or whole
    left, foot, right, top = *map(max, whole[:2], part[:2]), *map(min, whole[2:], part[2:])
    turn = document.value(document.trait(page, "/Rotate"))
    turn = turn % 360 if isinstance(turn, int) and turn % 90 == 0 else 0
    ways = {0: lambda x, y: (left + x, top - y), 90: lambda x, y: (left + y, foot + x),
            180: lambda x, y: (right - x, foot + y), 270: lambda x, y: (right - y, top - x)}
    one, other = ways[turn](*area[:2]), ways[turn](area[0] + area[2], area[1] + area[3])
    return turn, [*map(min, one, other), *map(max, one, other)]


def additions(document, request):
    """Returns the objects to add, by their names: new ones, and those of the document that are not as they were. Each
    is a value of qpdf's JSON, or the text of the object as bytes."""
    size = document.value(document.trailer.get("/Size"))
    names = (f"{at} 0 R" for at in range(max(document.last + 1, size if isinstance(size, int) else 0), 10 ** 9))
    page, field, signature = document.pages[request["page"]], next(names), next(names)
    changed = {}

    def joined(holder, key):
        """Adds the field to an array in a dictionary, or to the array's own object if it has one."""
        array = holder.get(key)
        if isinstance(array, str) and isinstance(document.value(array), list):
            # The form and the page can have the same one.
            changed[array] = [*document.row(array), field]
            return holder
        return {**holder, key: [*document.row(array), field]}

    root = document.trailer["/Root"]
    catalog = document.table(root)
    old = document.table(catalog.get("/AcroForm"))
    flags = document.value(old.get("/SigFlags"))
    # There are signatures, and the file is only to be added to.
    form = joined({**old, "/SigFlags": (flags if isinstance(flags, int) else 0) | 3}, "/Fields")
    if isinstance(catalog.get("/AcroForm"), str) and old:
        changed[catalog["/AcroForm"]] = form
    else:
        changed[root] = {**catalog, "/AcroForm": form}
    sheet = document.table(page)
    after = joined(sheet, "/Annots")
    if after is not sheet:
        changed[page] = after

    taken = {name for one in document.objects if isinstance(name := document.value(document.table(one).get("/T")), str)}
    title = next(name for at in range(1, 10 ** 9) if (name := f"u:Signature{at}") not in taken)
    widget = {"/Type": "/Annot", "/Subtype": "/Widget", "/FT": "/Sig", "/T": title, "/V": signature, "/P": page,
              "/F": SETTLED, "/Rect": [0, 0, 0, 0]}
    if request["area"]:
        turn, widget["/Rect"] = on_page(document, page, request["area"])
        seen = next(names)
        changed[seen] = request["looks"][turn // 90].encode()
        widget["/AP"] = {"/N": seen}
    return {**changed, field: widget, signature: request["signature"].encode()}


def last_table(path):
    """Returns the "place" of the last table in a file, and whether it is "packed", which is an object."""
    with open(path, "rb") as file:
        file.seek(max(0, os.fstat(file.fileno()).st_size - 2000))
        leads = LEADS.findall(file.read())
        if not leads:
            sys.exit(1)
        file.seek(int(leads[-1]))
        return {"place": int(leads[-1]), "packed": not file.read(20).lstrip().startswith(b"xref")}


def ending(document, places, start, old, mark):
    """Returns the end of the added part: the table of the added objects, of the same kind as the last one before it, by
    their places in the file. It begins at "start". The mark tells this file from the one before."""
    size = max(max(places) + 1, document.last + 1, document.value(document.trailer.get("/Size")) or 0)
    return table(document, places, start, size, old, mark) + f"startxref\n{start}\n%%EOF\n".encode()


def table(document, places, start, size, old, mark):
    """Returns the table of ending(), whose highest number is one below the size."""
    trailer = {"/Size": size, "/Root": document.trailer["/Root"], "/Prev": old["place"]}
    if "/Info" in document.trailer:
        trailer["/Info"] = document.trailer["/Info"]
    name = document.row(document.trailer.get("/ID"))
    if len(name) == 2:
        trailer["/ID"] = [document.value(name[0]), "b:" + mark]
    if old["packed"]:
        # The table is an object too, and has itself in it.
        places = {**places, size: (0, start)}
        trailer["/Size"] = size + 1
    runs = []
    for number in sorted(places):
        if runs and runs[-1][-1] == number - 1:
            runs[-1].append(number)
        else:
            runs.append([number])
    if not old["packed"]:
        lines = "".join(f"{run[0]} {len(run)}\n" + "".join(f"{places[one][1]:010} {places[one][0]:05} n \n"
                                                           for one in run) for run in runs)
        return f"xref\n{lines}trailer\n{written(trailer)}\n".encode()
    data = b"".join(b"\1" + places[one][1].to_bytes(5) + places[one][0].to_bytes(2) for run in runs for one in run)
    trailer.update({"/Type": "/XRef", "/W": [1, 5, 2], "/Index": [side for run in runs for side in (run[0], len(run))],
                    "/Length": len(data)})
    return f"{size} 0 obj\n{written(trailer)}\nstream\n".encode() + data + b"\nendstream\nendobj\n"


def appended(path, document, request):
    """Returns the part that is added to the file."""
    whole, data, places = os.path.getsize(path), b"\n", {}
    for name, value in additions(document, request).items():
        number, generation, _ = name.split()
        places[int(number)] = (int(generation), whole + len(data))
        text = value if isinstance(value, bytes) else written(value).encode()
        data += f"{number} {generation} obj\n".encode() + text + b"\nendobj\n"
    return data + ending(document, places, whole + len(data), last_table(path), secrets.token_hex(16))


def main(path):
    """Does what the input asks for."""
    request, source = begun(path)
    if "signature" in request:
        sys.stdout.buffer.write(appended(path, Document(source), request))
    else:
        print(json.dumps(verdict(path, source, request["ends"])))


if __name__ == "__main__":
    main(sys.argv[1])
