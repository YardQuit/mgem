#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes what is to be added to the end of one PDF for a signature. read.py runs this in a sandbox, and nothing else
should. It sees nothing of the key or the certificate.

    append.py PATH

The input is one line of JSON with the "password" of the PDF or null. Alone it asks whether a signature can be added,
and the output is {"problem": ...}: null, "locked" for a PDF with a password or limits, or "forbidden" when these, or
someone who has signed it before, do not allow any more signatures. With "signature", the text of the object of the
signature, the output is the added part itself. The signature is then in a field of its own on the "page" with that
number. With an "area" of the page it is seen there, with the "lines" of text in the area "words" and, unless "ink" is
null, a drawing as in read.py. All areas are in points from the upper left corner of the page as it is seen."""
import base64
import decimal
import json
import os
import re
import secrets
import sys
import zlib

import cairo
import gi

# Where read.py puts the other script. Python leaves out the folder of a script with -I.
sys.path.insert(0, "/run")
sys.dont_write_bytecode = True
from rewrite import REFERENCE, Document, begun, drawing, facts, penned  # noqa: E402

gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Pango, PangoCairo  # noqa: E402

LEADS = re.compile(rb"startxref\s+(\d+)")
# Letters of a name that need no other form.
PLAIN = re.compile(rb"[!\"$&'*+,\-.0-9:;=?@A-Z\\^_`a-z|~]")
# How the content of a page draws the parts of an outline.
OUTLINE = {cairo.PATH_MOVE_TO: "m", cairo.PATH_LINE_TO: "l", cairo.PATH_CURVE_TO: "c", cairo.PATH_CLOSE_PATH: "h"}
# What a widget is that is printed and cannot be moved.
SETTLED = 4 | 128


def refusal(source, document):
    """Returns why no signature can be added, or None."""
    lock = facts(source, "--json-key=encrypt")["encrypt"]
    if lock["encrypted"]:
        may = lock["capabilities"]
        return "locked" if may["modifyother"] and may["modifyannotations"] else "forbidden"
    root = document.table(document.trailer["/Root"])
    signatures = [document.table(document.table(root.get("/Perms")).get("/DocMDP"))]
    # Wherever a field is, as a form can hide it.
    for name in document.objects:
        entry = document.table(name)
        if entry.get("/V") is not None and document.value(document.trait(name, "/FT")) == "/Sig":
            signatures.append(document.table(entry["/V"]))
            if document.value(document.table(entry.get("/Lock")).get("/P")) == 1:
                return "forbidden"
    for rule in (document.table(rule) for one in signatures for rule in document.row(one.get("/Reference"))):
        if document.value(rule.get("/TransformMethod")) == "/DocMDP" \
                and document.value(document.table(rule.get("/TransformParams")).get("/P")) == 1:
            return "forbidden"
    return None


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


def outline(lines, area):
    """Returns the content that draws lines of text as large as they fit in an area [x, y, width, height], counted from
    its foot, at its left side. The letters are drawn as shapes, so that no font has to be in the file, whatever the
    language of a name."""
    context = cairo.Context(cairo.RecordingSurface(cairo.CONTENT_ALPHA, None))
    layout = PangoCairo.create_layout(context)
    layout.set_font_description(Pango.FontDescription("Sans 100"))
    layout.set_text("\n".join(lines), -1)
    PangoCairo.layout_path(context, layout)
    left, top, right, foot = context.path_extents()
    if right <= left or foot <= top:
        return ""
    scale = min(area[2] / (right - left), area[3] / (foot - top))
    # In the middle of its height.
    high = area[1] + (area[3] + (foot - top) * scale) / 2
    parts = []
    for kind, places in context.copy_path():
        parts += [f"{area[0] + (x - left) * scale:.2f} {high - (y - top) * scale:.2f}"
                  for x, y in zip(places[::2], places[1::2])] + [OUTLINE[kind]]
    return " ".join([*parts, "f"])


def look(request, turn):
    """Returns the object of what is seen of a signature on a page that is turned so far."""
    left, top, wide, high = request["area"]

    def within(area):
        return [area[0] - left, high - (area[1] - top) - area[3], area[2], area[3]]

    content = outline(request["lines"], within(request["words"]))
    if request["ink"]:
        x, y, across, up = within(request["ink"]["area"])
        content += " " + penned([[(x + right * across, y + (1 - down) * up) for right, down in stroke]
                                 for stroke in request["ink"]["strokes"]], request["ink"]["line"])
    # It stands upright when the page is seen. Its place and size come from the area of the field.
    upright = {0: [1, 0, 0, 1, 0, 0], 90: [0, 1, -1, 0, 0, 0], 180: [-1, 0, 0, -1, 0, 0], 270: [0, -1, 1, 0, 0, 0]}
    return drawing([0, 0, wide, high], content, Matrix=upright[turn], Resources={})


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
    """Returns the objects to add, by their names: new ones, and those of the document that are not as they were. The
    signature is the last."""
    size = document.value(document.trailer.get("/Size"))
    names = (f"{at} 0 R" for at in range(max(document.last + 1, size if isinstance(size, int) else 0), 10 ** 9))
    page, field, signature = document.pages[request["page"]], next(names), next(names)
    changed = {}

    def joined(holder, key):
        """Adds the field to an array in a dictionary, or to the array's own object if it has one."""
        array = holder.get(key)
        if isinstance(array, str) and isinstance(document.value(array), list):
            changed[array] = [*changed.get(array, document.row(array)), field]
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
        changed[seen] = look(request, turn)
        widget["/AP"] = {"/N": seen}
    return {**changed, field: widget, signature: None}


def table(document, places, start, size, old):
    """Returns the table of the added objects, of the same kind as the one before it, which begins at \"old\"."""
    trailer = {"/Size": size, "/Root": document.trailer["/Root"], "/Prev": old["place"]}
    if "/Info" in document.trailer:
        trailer["/Info"] = document.trailer["/Info"]
    name = document.row(document.trailer.get("/ID"))
    if len(name) == 2:
        trailer["/ID"] = [document.value(name[0]), "b:" + secrets.token_hex(16)]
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
    with open(path, "rb") as file:
        whole = os.fstat(file.fileno()).st_size
        file.seek(max(0, whole - 2000))
        leads = LEADS.findall(file.read())
        if not leads:
            sys.exit(1)
        file.seek(int(leads[-1]))
        old = {"place": int(leads[-1]), "packed": not file.read(20).lstrip().startswith(b"xref")}
    data, places = b"\n", {}
    for name, value in additions(document, request).items():
        number, generation, _ = name.split()
        places[int(number)] = (int(generation), whole + len(data))
        if value is None:
            text = request["signature"].encode()
        elif isinstance(value, dict) and "stream" in value:
            packed = zlib.compress(base64.b64decode(value["stream"]["data"]))
            means = {**value["stream"]["dict"], "/Filter": "/FlateDecode", "/Length": len(packed)}
            text = written(means).encode() + b"\nstream\n" + packed + b"\nendstream"
        else:
            text = written(value).encode()
        data += f"{number} {generation} obj\n".encode() + text + b"\nendobj\n"
    start = whole + len(data)
    size = max(max(places) + 1, document.last + 1, document.value(document.trailer.get("/Size")) or 0)
    return data + table(document, places, start, size, old) + f"startxref\n{start}\n%%EOF\n".encode()


def main(path):
    """Does what the input asks for."""
    request, source = begun(path)
    document = Document(source)
    if "signature" in request:
        sys.stdout.buffer.write(appended(path, document, request))
    else:
        print(json.dumps({"problem": refusal(source, document)}))


if __name__ == "__main__":
    main(sys.argv[1])
