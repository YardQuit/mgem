#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes one PDF with its pages in another order, by qpdf. read.py runs this in a sandbox, and nothing
else should.

    rewrite.py PATH

The input is one line of JSON: the "password" or null, and "pages" as a list of [page, turn], with the
number of the page in the file from 0 and the degrees that it is turned to the right. The output is the new
PDF, with the same password. When it fails, the exit status is not 0.

With "pictures" some pages become pictures, and nothing is kept of the document but what the other pages draw. It is
a list of [page, wide, high, across, down], with the size of the page in points and that of its picture in pixels.
Its data is in PICTURES, in a file with the number of the page: three bytes for a pixel, deflated. With "hidden" as
true it is only told which pages can hide something that is not drawn, so that they are to be pictures too:
{"hidden": [3]}. With "flat" as true the output is the document with its form and its marks drawn into the pages, as
they are in the new one."""
import base64
import json
import os
import re
import resource
import shutil
import subprocess
import sys

# What qpdf is asked for goes through files, as there can be more of it than fits on a command line.
WORDS, SECRET, CHANGES = "/tmp/words", "/tmp/secret", "/tmp/changes"
# What a JSON file that changes a PDF begins with. qpdf wants all of it, and uses only the first two.
HEAD = {"jsonversion": 2, "pdfversion": "1.7", "pushedinheritedpageresources": False, "calledgetallpages": False,
        "maxobjectid": 1}
# Where the pictures of pages are, and where the documents and data go that are made on the way.
PICTURES, OPEN, FLAT, DATA = "/run/pictures", "/tmp/open.pdf", "/tmp/flat.pdf", "/tmp/data"
# How one object names another in the JSON of qpdf.
REFERENCE = re.compile(r"\d+ \d+ R")
# What a page is drawn with, besides its resources.
PAGE = ("/MediaBox", "/CropBox", "/Rotate", "/UserUnit", "/Group", "/Contents")
# The kinds of resources that a page or drawing uses by their names. Those of marked content are left out: they tell
# of what is drawn, and do not change it.
KINDS = ("/Font", "/XObject", "/ExtGState", "/Pattern", "/Shading", "/ColorSpace")
# What the standard has fonts, pictures, drawings, patterns and colours drawn by. All else is left out, as it can be
# anything: private data of programs, attached files, descriptions, or the way to other parts of the document.
DRAWN = {"/" + key for key in """
    Type Subtype Name Filter DecodeParms Predictor Colors Columns EarlyChange K EndOfLine EncodedByteAlign Rows
    EndOfBlock BlackIs1 DamagedRowsBeforeError JBIG2Globals ColorTransform
    Width Height BitsPerComponent ColorSpace Intent ImageMask Mask Decode Interpolate SMask SMaskInData Matte
    FormType BBox Matrix Group S CS I
    PatternType PaintType TilingType XStep YStep Shading ExtGState
    ShadingType Background AntiAlias Function Domain Coords Extend BitsPerCoordinate BitsPerFlag VerticesPerRow
    FunctionType Range Size Order Encode C0 C1 N Functions Bounds
    LW LC LJ ML D RI OP op OPM Font BG BG2 UCR UCR2 TR TR2 FL SM SA BM CA ca AIS TK G BC
    WhitePoint BlackPoint Gamma Alternate
    BaseFont FirstChar LastChar Widths FontDescriptor Encoding ToUnicode FontBBox FontMatrix DescendantFonts
    CIDSystemInfo DW W DW2 W2 CIDToGIDMap BaseEncoding Differences Registry Ordering Supplement
    FontName FontFamily FontStretch FontWeight Flags ItalicAngle Ascent Descent Leading CapHeight XHeight StemV StemH
    AvgWidth MaxWidth MissingWidth FontFile FontFile2 FontFile3 Length1 Length2 Length3 CMapName WMode UseCMap
    """.split()}
# How the content of a page uses each kind, and the lists of marked content, which say what is in a layer.
NAME, SPACE = rb"[^\x00\t\n\f\r ()<>\[\]{}/%]*", rb"(?:[\x00\t\n\f\r ]|%[^\r\n]*[\r\n])+"
USES = {kind: re.compile(rb"/(" + NAME + rb")" + after) for kind, after in (
    ("/Font", SPACE + rb"[-+.\d]+" + SPACE + rb"Tf"), ("/XObject", SPACE + rb"Do"),
    ("/ExtGState", SPACE + rb"gs"), ("/Pattern", SPACE + rb"(?:scn|SCN)"), ("/Shading", SPACE + rb"sh"),
    # Any name, as pictures within the content name theirs in several ways.
    ("/ColorSpace", rb""), ("/Properties", SPACE + rb"(?:BDC|DP)"))}
# A name at the end, and after it at most the size of a font.
LAST = re.compile(rb"/(" + NAME + rb")(?:" + SPACE + rb"[-+.\d]+)?" + rb"(?:" + SPACE + rb")?\Z")
# What sets the colour of a line, by how many numbers the colour has.
STROKING = {1: "G", 3: "RG", 4: "K"}
# The flag of a field that shows dots in place of what is typed.
SECRET_FIELD = 1 << 13
# Flags of an annotation that is not seen: invisible, hidden and not to be viewed. The other is for one that is printed.
UNSEEN, PRINTED = 1 | 2 | 32, 4
# The marks that poppler draws when they have no look of their own. Two others are told of in another way or belong to
# one that is, and a field without a look is most often empty.
SKETCHED = {"/" + kind for kind in """
    Text Link FreeText Line Square Circle Polygon PolyLine Highlight Underline Squiggly StrikeOut Stamp Ink
    FileAttachment Popup Widget""".split()}
# Marks that play or show something besides their look, which is only a picture of it.
PLAYED = {"/Screen", "/RichMedia", "/Movie", "/Sound", "/3D"}
# Actions that show other things in the document or start a program, whoever sets them off.
TURNING = {"/Hide", "/SetOCGState", "/Launch"}
# What a picture or drawing has when others can show something else in its place: another picture for print, and a page
# or picture of another file.
REPLACED = ("/Alternates", "/Ref", "/OPI")
# What qpdf complains of though it can only be read in one way. Any other complaint is one too many, above all about
# streams or a table that it has to put together itself.
SAID = r"WARNING: [^ ]+(?:, object \d+ \d+ at offset \d+| \((?:object \d+ \d+, )?offset \d+\))?: "
HARMLESS = [re.compile(SAID + words) for words in (
    # A page that draws nothing by a name can leave them out, and one that does shows the same without them.
    r"kid \d+ \(from 0\) Resources is missing or invalid; repairing",
    # That is what the standard says of an object that is not there, too.
    r"empty object treated as null")]
# More objects told of than there are does no harm. Objects beyond the number told are to be left out by the standard,
# and most programs show them.
COUNTED = re.compile(SAID + r"reported number of objects \((\d+)\) is not one plus the highest object number \((\d+)\)")
DONE = "qpdf: operation succeeded with warnings"


class Repaired(Exception):
    """The document is not written as it is to be. qpdf has made something of it, and others can make something else."""


def qpdf(*words, **options):
    """Runs qpdf with a word to a line of a file, and returns it when it is done."""
    with open(WORDS, "w", encoding="utf-8") as file:
        file.write("".join(word + "\n" for word in words))
    done = subprocess.run(["/usr/bin/qpdf", "@" + WORDS], stdin=subprocess.DEVNULL, check=False, **options)
    # With 3 there was something to mend, and it was.
    if done.returncode not in (0, 3):
        sys.exit(1)
    return done


def harmless(line):
    """Returns whether a line of what qpdf complains of is nothing that another program could read differently."""
    counted = COUNTED.fullmatch(line)
    return line == DONE or any(one.fullmatch(line) for one in HARMLESS) \
        or bool(counted) and int(counted[1]) > int(counted[2])


def facts(source, *words, mended=True):
    """Returns what qpdf tells about the document as JSON. One that it has to mend is Repaired without "mended", unless
    that is harmless."""
    done = qpdf(*source, "--json=2", *words, stdout=subprocess.PIPE, stderr=None if mended else subprocess.PIPE)
    if done.returncode and not mended \
            and not all(map(harmless, done.stderr.decode(errors="replace").splitlines())):
        raise Repaired
    return json.loads(done.stdout)


def unpacked(source):
    """Returns the source of a copy whose objects are not packed together, and the options to write a document packed as
    this one is. qpdf forgets a change to a packed object when it reads another one of the same pack later."""
    packed = facts(source, "--json-key=qpdf", "--json-object=trailer")["qpdf"][1]["trailer"]["value"].get("/Type")
    qpdf(*source, "--object-streams=disable", OPEN)
    return [OPEN, *source[1:]], ["--object-streams=generate"] if packed == "/XRef" else []


def leaves(entry, kept):
    """Returns whether a bookmark leads to a page that is taken out."""
    page = entry["destpageposfrom1"]
    return page is not None and page - 1 not in kept


def thinned(entries, kept):
    """Returns the bookmarks without those of pages that are taken out. One stays while it has others below it."""
    found = []
    for entry in entries:
        below = thinned(entry["kids"], kept)
        if below or not leaves(entry, kept):
            found.append({**entry, "kids": below})
    return found


def seen(entries):
    """Returns how many bookmarks are seen while those that are shut stay so."""
    return sum(1 + (seen(entry["kids"]) if entry["open"] else 0) for entry in entries)


def tie(values, name, entries, kept):
    """Notes in the values of the objects how the bookmarks below the object of that name hang together."""
    for key in ("/First", "/Last"):
        values[name].pop(key, None)
    if entries:
        values[name].update({"/First": entries[0]["object"], "/Last": entries[-1]["object"]})
    for at, entry in enumerate(entries):
        value = values[entry["object"]]
        for key in ("/Prev", "/Next", "/Count"):
            value.pop(key, None)
        if at > 0:
            value["/Prev"] = entries[at - 1]["object"]
        if at + 1 < len(entries):
            value["/Next"] = entries[at + 1]["object"]
        if entry["kids"]:
            value["/Count"] = seen(entry["kids"]) * (1 if entry["open"] else -1)
        if leaves(entry, kept):
            value.pop("/Dest", None)
            value.pop("/A", None)
        tie(values, entry["object"], entry["kids"], kept)


def flat(entries):
    """Returns all bookmarks in one list."""
    return [one for entry in entries for one in [entry, *flat(entry["kids"])]]


def bookmarks(source, kept):
    """Returns the options that take out the bookmarks of the pages that are not kept."""
    before = facts(source, "--json-key=outlines")["outlines"]
    if not any(leaves(entry, kept) for entry in flat(before)):
        return []

    def objects(wanted):
        # In a damaged document it can be any text, also one with a line that qpdf would take for an option.
        if not all(isinstance(name, str) and re.fullmatch(r"trailer|\d+ \d+ R", name) for name in wanted):
            sys.exit(1)
        asked = ("--json-object=" + name.removesuffix(" R").replace(" ", ",") for name in wanted)
        found = facts(source, "--json-key=qpdf", *asked)["qpdf"][1]
        return {name.removeprefix("obj:"): entry["value"] for name, entry in found.items()}

    catalog = objects(["trailer"])["trailer"]["/Root"]
    root = objects([catalog])[catalog]["/Outlines"]
    after = thinned(before, kept)
    values = objects([root, *(entry["object"] for entry in flat(after))])
    tie(values, root, after, kept)
    values[root]["/Count"] = seen(after)
    return changing({name: {"value": value} for name, value in values.items()})


def named(name):
    """Returns a name as it is meant, as any of its letters can be written as a number."""
    return re.sub(rb"#([0-9A-Fa-f]{2})", lambda found: bytes([int(found[1], 16)]), name)


def names_in(data):
    """Returns for each kind of resource the names of those that the content of a page draws with. Some can be from
    within a text, which does no harm."""
    found = {kind: {named(name) for name in use.findall(data)} for kind, use in USES.items()}
    # The content can go on in another stream, with what is done with the last name.
    last = LAST.search(data, max(0, len(data) - 1000))
    return {kind: names | {named(last[1])} if last else names for kind, names in found.items()}


def plain(key):
    """Returns the name that a key of the JSON stands for, without its slash. qpdf writes n: before one that is no
    text, and then the name as it is in the file."""
    return named(key[3:].encode()) if key.startswith("n:/") else key[1:].encode()


class Document:
    """The objects of a document, by their names in the JSON of qpdf, and its pages in order."""

    def __init__(self, source, mended=True):
        self.source = source
        found = facts(source, "--json-key=qpdf", "--json-key=pages", mended=mended)
        self.last = found["qpdf"][0]["maxobjectid"]
        self.objects = {name.removeprefix("obj:"): entry for name, entry in found["qpdf"][1].items()}
        self.pages = [page["object"] for page in found["pages"]]
        self.trailer = self.objects.pop("trailer")["value"]
        # For each stream with a drawing the names that it uses, once they are learnt, and the streams without.
        self.names, self.unread, self.empty = None, set(), set()

    def value(self, value):
        """Returns what a value means: the object that it names, of a stream the dictionary, or itself."""
        for _ in range(100):
            if not isinstance(value, str) or not REFERENCE.fullmatch(value):
                return value
            entry = self.objects.get(value, {})
            value = entry["stream"]["dict"] if "stream" in entry else entry.get("value")
        return None

    def table(self, value):
        """Returns what a value means if that is a dictionary, and otherwise an empty one."""
        found = self.value(value)
        return found if isinstance(found, dict) else {}

    def row(self, value):
        """Returns what a value means if that is an array, and otherwise an empty one."""
        found = self.value(value)
        return found if isinstance(found, list) else []

    def trait(self, page, key):
        """Returns what a page has under a key, itself or from those above it."""
        page = self.table(page)
        for _ in range(100):
            if self.value(page.get(key)) is not None:
                return page[key]
            page = self.table(page.get("/Parent"))
        return None

    def named_places(self):
        """Returns the places that links lead to by a name."""
        root = self.table(self.trailer["/Root"])
        found, seen, todo = dict(self.table(root.get("/Dests"))), set(), [self.table(root.get("/Names")).get("/Dests")]
        while todo:
            branch = todo.pop()
            if isinstance(branch, str):
                if branch in seen:
                    continue
                seen.add(branch)
            leaf = self.row(self.table(branch).get("/Names"))
            found.update((name, place) for name, place in zip(leaf[::2], leaf[1::2]) if isinstance(name, str))
            todo += self.row(self.table(branch).get("/Kids"))
        return found

    def learn(self):
        """Finds the names that each stream with a drawing uses. Those that cannot be read are in unread, and those with
        nothing in them in empty."""
        wanted = sorted(Drawn(self, self.pages).drawings)
        names = {}
        if wanted:
            os.mkdir(DATA)
            asked = ("--json-object=" + name.removesuffix(" R").replace(" ", ",") for name in wanted)
            found = facts(self.source, "--json-key=qpdf", "--json-stream-data=file",
                          f"--json-stream-prefix={DATA}/part", *asked)["qpdf"][1]
            for name, entry in found.items():
                if "/Filter" not in entry.get("stream", {"dict": ["/Filter"]})["dict"]:
                    with open(entry["stream"]["datafile"], "rb") as file:
                        data = file.read()
                    names[name.removeprefix("obj:")] = names_in(data)
                    if not data:
                        self.empty.add(name.removeprefix("obj:"))
            shutil.rmtree(DATA)
        self.names, self.unread = names, set(wanted) - names.keys()


class Drawn:
    """What some pages of a document are drawn with, and nothing else of it. Before the document has learnt its names,
    these are all resources that the pages have, and then only those that they use."""

    def __init__(self, document, pages):
        self.document = document
        # The objects that the pages lead to, and what is left of each.
        self.kept = {}
        # The streams that draw, and so can use resources by their names.
        self.drawings = set()
        # The layers that something in use belongs to.
        self.layers = []
        self.todo = []
        self.pages = {page: self.collected(page) for page in pages}

    def collected(self, page):
        """Returns a page with only what it is drawn with, after what that leads to is in kept."""
        document = self.document
        own = {key: value for key in PAGE if (value := document.trait(page, key)) is not None}
        contents = self.contents(own.get("/Contents"))
        if "/Contents" in own:
            own["/Contents"] = contents
        found = {"/Type": "/Page", **{key: self.cleaned(value) for key, value in own.items()},
                 "/Resources": self.used(document.trait(page, "/Resources"), contents)}
        while self.todo:
            name = self.todo.pop()
            if name in self.kept:
                continue
            entry = document.objects.get(name, {"value": None})
            self.kept[name] = {"stream": {"dict": self.cleaned(entry["stream"]["dict"], name)}} if "stream" in entry \
                else {"value": self.cleaned(entry["value"])}
        return found

    def contents(self, value):
        """Returns the names of the streams that the content of a page is in, without empty ones: qpdf packs those to
        nothing at all, and poppler reads no further than to such a one."""
        streams = self.document.row(value) if isinstance(self.document.value(value), list) else [value]
        return [name for name in streams if name not in self.document.empty]

    def cleaned(self, value, name=None):
        """Returns a value with only what is drawn by, and puts the objects that it leads to on the list. The name is
        that of a stream, when it is what is told of one."""
        if isinstance(value, list):
            return [self.cleaned(one) for one in value]
        if isinstance(value, dict):
            if "/OC" in value:
                self.layers.append(self.document.table(value["/OC"]))
            found = {key: self.cleaned(one) for key, one in value.items() if key in DRAWN}
            # The letters of a font that draws them, each under a name of its own.
            letters = self.document.table(value.get("/CharProcs"))
            if letters:
                found["/CharProcs"] = {key: self.cleaned(one) for key, one in letters.items()}
            if "/Resources" in value:
                found["/Resources"] = self.used(value["/Resources"], [name] if name else list(letters.values()))
            return found
        if isinstance(value, str) and REFERENCE.fullmatch(value):
            self.todo.append(value)
        return value

    def used(self, resources, streams):
        """Returns those of these resources that the streams use. A program can give the same ones to all pages."""
        document = self.document
        resources = document.table(resources)
        if document.names is None:
            self.note(resources, streams)
            wanted = None
        else:
            wanted = self.words(resources, streams)
            self.layers += [layer for key, entry in document.table(resources.get("/Properties")).items()
                            if plain(key) in wanted["/Properties"]
                            and ((layer := document.table(entry)).get("/Type") == "/OCG" or "/OCGs" in layer
                                 or layer.get("/Type") == "/OCMD")]
        return {kind: {key: self.cleaned(entry) for key, entry in document.table(resources[kind]).items()
                       if wanted is None or plain(key) in wanted[kind]
                       or kind == "/ColorSpace" and key in ("/DefaultGray", "/DefaultRGB", "/DefaultCMYK")}
                for kind in KINDS if kind in resources}

    def note(self, resources, streams):
        """Notes which streams draw: these, and those that the resources stand for."""
        document = self.document
        parts = list(streams)
        for kind in ("/XObject", "/Pattern", "/ExtGState", "/Font"):
            for entry in document.table(resources.get(kind)).values():
                means = document.table(entry)
                parts += [entry, document.table(means.get("/SMask")).get("/G"),
                          *document.table(means.get("/CharProcs")).values()]
        self.drawings |= {part for part in parts if isinstance(part, str) and "stream" in document.objects.get(part, {})
                          and document.value(document.table(part).get("/Subtype")) != "/Image"}

    def words(self, resources, streams):
        """Returns by kind the names that streams use, themselves or in a part of them that has no resources of its
        own."""
        document, seen, todo = self.document, set(), list(streams)
        found = {kind: set() for kind in USES}
        while todo:
            one = todo.pop()
            if not isinstance(one, str) or one in seen:
                continue
            seen.add(one)
            for kind, names in document.names.get(one, {}).items():
                new = names - found[kind]
                found[kind] |= new
                if new and kind in KINDS:
                    for key, entry in document.table(resources.get(kind)).items():
                        if plain(key) in new:
                            todo += self.without(entry)
        return found

    def without(self, entry):
        """Returns the drawings that a resource stands for and that have no resources of their own."""
        document, means = self.document, self.document.table(entry)
        if "/CharProcs" in means:
            return [] if "/Resources" in means else list(document.table(means["/CharProcs"]).values())
        return [part for part in (entry, document.table(means.get("/SMask")).get("/G"))
                if "/Resources" not in document.table(part)]


def cropped(document, page):
    """Returns whether a page is larger than what is seen of it, so that something can stand outside."""
    boxes = [[document.value(side) for side in document.row(document.trait(page, key))]
             for key in ("/CropBox", "/MediaBox")]
    if not all(len(box) == 4 and all(isinstance(side, (int, float)) for side in box) for box in boxes):
        return bool(boxes[0])
    (left, foot, right, top), whole = ((*map(min, box[:2], box[2:]), *map(max, box[:2], box[2:])) for box in boxes)
    return left > whole[0] + 1 or foot > whole[1] + 1 or right < whole[2] - 1 or top < whole[3] - 1


def tables(value):
    """Returns all dictionaries that are written into a value."""
    parts = value.values() if isinstance(value, dict) else value if isinstance(value, list) else ()
    return ([value] if isinstance(value, dict) else []) + [one for part in parts for one in tables(part)]


def actions(document, *starts):
    """Returns all actions that these values lead to, as dictionaries, one after the other or by what sets them off."""
    todo, seen, found = list(starts), set(), []
    while todo:
        value = todo.pop()
        if isinstance(value, str):
            if value in seen:
                continue
            seen.add(value)
        for one in tables(document.value(value)):
            found.append(one)
            todo += [part for key, part in one.items() if key not in ("/D", "/Dest", "/P", "/Parent", "/T")
                     and isinstance(part, str) and REFERENCE.fullmatch(part)]
            # Only here is a list one of actions. Elsewhere it can be a place to go to, or a part of the text.
            todo += [part for part in document.row(one.get("/Next"))
                     if isinstance(part, str) and REFERENCE.fullmatch(part)]
    return found


def acts(document, by_itself, by_hand):
    """Returns the kinds of unseen() that actions belong to: "script", and "action" for one that turns something in the
    document or starts a program, or does more than go to a place in it without being asked."""
    alone, asked = actions(document, *by_itself), actions(document, *by_hand)
    found = {"script"} if any("/JS" in one for one in alone + asked) else set()
    if any(document.value(one.get("/S")) not in (None, "/GoTo", "/JavaScript") for one in alone) \
            or any(document.value(one.get("/S")) in TURNING for one in asked):
        found.add("action")
    return found


def unseen_mark(document, mark):
    """Returns the kinds of unseen() that a mark on a page belongs to for what it is itself."""
    flags, kind = document.value(mark.get("/F")), document.value(mark.get("/Subtype"))
    flags = flags if isinstance(flags, int) else 0
    found = {"file"} if kind == "/FileAttachment" else set()
    if flags & (PRINTED | UNSEEN) in (PRINTED | 32, PRINTED | 32 | 1):
        return found | {"print"}
    # A signature that is not to be seen is often hidden, and so is the paper of a note that is shut.
    if kind == "/Popup" or kind == "/Widget" and document.value(document.trait(mark, "/FT")) == "/Sig":
        return found
    if flags & (2 | 32) or kind in PLAYED or kind not in SKETCHED and not document.table(mark.get("/AP")).get("/N"):
        found.add("mark")
    return found


def unseen(source, document):
    """Returns what a document holds that is not shown here and that others could show, by its kind:

    "print"   marks that are only printed
    "mark"    marks that are hidden, or that poppler does not draw or play
    "layer"   what can be in a layer that is off
    "script"  scripts
    "action"  actions that show or hide something, start a program, or do anything when the document or a page is opened
              but go to a place in it
    "file"    attached files
    "other"   pictures and drawings with another one for print or from another file
    "form"    one in XFA, which is another document beside the pages
    "look"    a form that others are to draw anew from what is filled in

    Each has a list of the pages where it is known to be, which is empty for one that belongs to the whole document."""
    root = document.table(document.trailer["/Root"])
    form = document.table(root.get("/AcroForm"))
    written = [one for entry in document.objects.values()
               for one in tables(entry["stream"]["dict"] if "stream" in entry else entry.get("value"))]
    found = {}
    if document.value(form.get("/XFA")) is not None:
        found["form"] = []
    if document.value(form.get("/NeedAppearances")) is True and document.row(form.get("/Fields")):
        found["look"] = []
    if any("/EF" in one for one in written):
        found["file"] = []
    # Also those that no page or mark leads to, as a form or the names of the document can.
    if any("/JS" in one for one in written):
        found["script"] = []
    if any(document.value(one.get("/S")) in TURNING for one in written) \
            or "action" in acts(document, (root.get("/OpenAction"), root.get("/AA")), ()):
        found["action"] = []
    replaced = any(key in one for one in written for key in REPLACED)
    for at, page in enumerate(document.pages):
        marks = list(map(document.table, document.row(document.table(page).get("/Annots"))))
        kinds = acts(document, [document.table(page).get("/AA"), *(document.trait(mark, "/AA") for mark in marks)],
                     [mark.get("/A") for mark in marks]).union(*(unseen_mark(document, mark) for mark in marks))
        if replaced and any(key in document.table(name) for name in Drawn(document, [page]).kept for key in REPLACED):
            kinds.add("other")
        for kind in kinds:
            found.setdefault(kind, []).append(at)
    if document.table(root.get("/OCProperties")) and (layers := hidden(unpacked(source)[0])["layer"]):
        found["layer"] = layers
    return found


def hidden(source):
    """Returns the pages that can hide something, by where it can be: in a "layer" that is not shown, or in "other"
    places: outside of the edge, under a mark for redacting that another program has not carried out, or in content that
    qpdf cannot read."""
    before = Document(source)
    layers = before.table(before.table(before.trailer["/Root"]).get("/OCProperties"))
    usual = before.table(layers.get("/D"))
    # What is switched off, or is shown only by other rules than that.
    shut = before.value(usual.get("/BaseState")) not in (None, "/ON") \
        or any(before.row(usual.get(key)) for key in ("/OFF", "/AS"))
    # With the marks drawn into the pages, as they can have layers too.
    flattened(source)
    document = Document([FLAT, *source[1:]])
    document.learn()
    found = {"layer": [], "other": []}
    for at, (page, old) in enumerate(zip(document.pages, before.pages, strict=True)):
        drawn = Drawn(document, [page])
        marks = list(map(before.table, before.row(before.table(old).get("/Annots"))))
        used = drawn.layers + [before.table(mark["/OC"]) for mark in marks if "/OC" in mark]
        if not document.unread.isdisjoint(drawn.kept) or cropped(document, page) \
                or any(before.value(mark.get("/Subtype")) == "/Redact" for mark in marks):
            found["other"].append(at)
        if used and (shut or any(layer.get("/Type") != "/OCG" for layer in used)):
            found["layer"].append(at)
    return found


def looks(document, mark):
    """Returns what a mark looks like that is a drawing by hand or a highlight, as an object of its own with the area
    of the mark as its box. For any other mark, and one that has that already, it is None. poppler and others leave it
    out, and qpdf would then leave out the mark."""
    if document.table(mark.get("/AP")):
        return None

    def numbers(value):
        """Returns the numbers in an array."""
        return [side for side in map(document.value, document.row(value)) if isinstance(side, (int, float))]

    kind = document.value(mark.get("/Subtype"))
    if kind == "/Highlight":
        return highlighted(numbers(mark.get("/QuadPoints")), numbers(mark.get("/C")))
    if kind != "/Ink":
        return None
    lines = [numbers(line) for line in document.row(mark.get("/InkList"))]
    box, border, colour = (numbers(mark.get(key)) for key in ("/Rect", "/Border", "/C"))
    wide = document.value(document.table(mark.get("/BS")).get("/W", border[2] if len(border) > 2 else 1))
    if len(box) != 4 or not isinstance(wide, (int, float)):
        return None
    ink = " ".join([*map(str, colour), STROKING[len(colour)]]) + " " if len(colour) in STROKING else ""
    return drawing(box, ink + penned([list(zip(line[::2], line[1::2])) for line in lines if len(line) > 3], wide,
                                     # poppler draws it so.
                                     "0 J 0 j"))


def highlighted(corners, colour):
    """Returns the object of a highlight over areas, of which each has four corners, or None when it has none. It has
    round ends, as poppler draws it."""
    if len(corners) < 8 or len(corners) % 8 or len(colour) not in STROKING:
        return None
    parts, round_by = [], 0
    for at in range(0, len(corners), 8):
        (ax, ay), (bx, by), (cx, cy), (dx, dy) = zip(corners[at:at + 8:2], corners[at + 1:at + 8:2])
        out = abs(ay - cy) / 4
        round_by = max(round_by, out)
        places = (cx, cy), (cx - out, cy + out), (ax - out, ay - out), (ax, ay), \
            (bx, by), (bx + out, by - out), (dx + out, dy + out), (dx, dy)
        parts.append("{} m {} {} {} c {} l {} {} {} c f".format(*(f"{x:.2f} {y:.2f}" for x, y in places)))
    box = [min(corners[::2]) - round_by, min(corners[1::2]), max(corners[::2]) + round_by, max(corners[1::2])]
    return drawing(box, " ".join(["/Over gs", *map(str, colour), STROKING[len(colour)].lower(), *parts]),
                   Resources={"/ExtGState": {"/Over": {"/BM": "/Multiply"}}})


def flattened(source):
    """Writes the document to FLAT with the fields of its form and the marks on its pages drawn into them, as they are
    seen. The signs of notes and of attached files are left out, since what they stand for is, and so are fields for a
    password, which qpdf would write out."""
    document = Document(source)

    def stays(mark):
        means = document.table(mark)
        flags = document.value(means.get("/F"))
        return document.value(means.get("/Subtype")) not in ("/Text", "/Popup", "/FileAttachment", "/Link") \
            and not (isinstance(flags, int) and flags & UNSEEN) \
            and not (isinstance(kind := document.value(document.trait(mark, "/Ff")), int) and kind & SECRET_FIELD
                     and document.value(document.trait(mark, "/FT")) == "/Tx")

    changed, names = {}, (f"{at} 0 R" for at in range(document.last + 1, 10 ** 9))
    for page in document.pages:
        found = []
        for mark in filter(stays, document.row(document.table(page).get("/Annots"))):
            drawn = looks(document, document.table(mark))
            if drawn:
                name = next(names)
                changed[name] = drawn
                mark = {**document.table(mark), "/AP": {"/N": name}, "/Rect": drawn["stream"]["dict"]["/BBox"]}
            found.append(mark)
        if document.row(document.table(page).get("/Annots")):
            changed[page] = {"value": {**document.table(page), "/Annots": found}}
    qpdf(*source, *changing(changed), "--generate-appearances", "--flatten-annotations=all", FLAT)


def penned(strokes, wide, pen="1 J 1 j"):
    """Returns the content that draws lines through these places with a pen that is so wide, and round unless it is told
    to be another."""
    lines = (" ".join(f"{x:.3f} {y:.3f} {'l' if at else 'm'}" for at, (x, y) in enumerate(line)) for line in strokes)
    return f"{wide:.3f} w {pen} " + " ".join(line + " S" for line in lines)


def drawing(box, content, **more):
    """Returns the object of a drawing for a mark or a field, in the JSON of qpdf."""
    return {"stream": {"data": base64.b64encode(content.encode()).decode(), "dict": {
        "/Type": "/XObject", "/Subtype": "/Form", "/BBox": box, **{"/" + key: value for key, value in more.items()}}}}


def changing(objects):
    """Returns the option that puts objects into a document."""
    with open(CHANGES, "w", encoding="utf-8") as file:
        json.dump({"version": 2, "qpdf": [HEAD, {name if name == "trailer" else f"obj:{name}": entry
                                                 for name, entry in objects.items()}]}, file)
    return ["--update-from-json=" + CHANGES]


def jumps(document, page, places, there):
    """Returns the links of a page to others that are there. Where they lead is written anew, as a name can tell
    something. The address of any other link is not seen on the page, so that link is left out."""
    found = []
    for mark in map(document.table, document.row(document.table(page).get("/Annots"))):
        if document.value(mark.get("/Subtype")) != "/Link":
            continue
        action = document.table(mark.get("/A"))
        to = document.value(mark.get("/Dest", action.get("/D") if action.get("/S") == "/GoTo" else None))
        if isinstance(to, str):
            to = document.value(places.get(to))
        to = document.row(to.get("/D") if isinstance(to, dict) else to)
        area = [document.value(side) for side in document.row(mark.get("/Rect"))]
        if to and to[0] in there and len(area) == 4 and all(isinstance(side, (int, float)) for side in area):
            high = to[3] if to[1:2] == ["/XYZ"] and len(to) > 3 and isinstance(to[3], (int, float)) else None
            found.append({"/Type": "/Annot", "/Subtype": "/Link", "/Rect": area, "/Border": [0, 0, 0],
                          "/Dest": [to[0], "/XYZ", None, high, None]})
    return found


def bare(source, packing, pages, pictures):
    """Writes out a new document of these pages, of which some are pictures, with these options for qpdf. It gets a
    new catalog, a new list of pages and new pages, and qpdf leaves out all that these do not lead to."""
    before = Document(source)
    places = before.named_places()
    flattened(source)
    source = [FLAT, *source[1:]]
    document = Document(source)
    if len(document.pages) != len(before.pages):
        sys.exit(1)
    names = {page: document.pages[page] for page, _ in pages}
    document.learn()
    drawn = Drawn(document, [name for page, name in names.items() if page not in pictures])
    if not document.unread.isdisjoint(drawn.kept):
        sys.exit(1)
    after = {name: entry for name, entry in drawn.kept.items() if entry != document.objects.get(name)}
    fresh = (f"{at} 0 R" for at in range(max(document.last, before.last) + 1, 10 ** 9))
    root, tree = next(fresh), next(fresh)
    # Links are told by the names that the pages had before.
    now = {before.pages[page]: name for page, name in names.items()}
    for page, turn in pages:
        if page in pictures:
            _, wide, high, across, down = pictures[page]
            picture, content = next(fresh), next(fresh)
            after[picture] = {"stream": {"datafile": f"{PICTURES}/{page}", "dict": {
                "/Type": "/XObject", "/Subtype": "/Image", "/Width": across, "/Height": down, "/BitsPerComponent": 8,
                "/ColorSpace": "/DeviceRGB", "/Filter": "/FlateDecode"}}}
            draw = base64.b64encode(f"q {wide:.4f} 0 0 {high:.4f} 0 0 cm /Page Do Q".encode()).decode()
            after[content] = {"stream": {"data": draw, "dict": {}}}
            value = {"/Type": "/Page", "/MediaBox": [0, 0, wide, high], "/Contents": content,
                     "/Resources": {"/XObject": {"/Page": picture}}, "/Rotate": turn}
        else:
            value = drawn.pages[names[page]]
            own = document.value(value.get("/Rotate"))
            value["/Rotate"] = ((own if isinstance(own, int) else 0) + turn) % 360
            links = jumps(before, before.pages[page], places, now)
            if links:
                value["/Annots"] = [{**link, "/Dest": [now[link["/Dest"][0]], *link["/Dest"][1:]]} for link in links]
        after[names[page]] = {"value": {**value, "/Parent": tree}}
    after[tree] = {"value": {"/Type": "/Pages", "/Count": len(pages), "/Kids": [names[page] for page, _ in pages]}}
    after[root] = {"value": {"/Type": "/Catalog", "/Pages": tree}}
    trailer = {"/Root": root, "/Size": document.trailer["/Size"]}
    if "/Encrypt" in document.trailer:
        trailer.update({key: document.trailer[key] for key in ("/Encrypt", "/ID")})
    after["trailer"] = {"value": trailer}
    qpdf(*source, *changing(after), *packing, "-")


def begun(path):
    """Sets the limits, and returns the request and the document as qpdf is to be told of it."""
    # As in inside.py.
    resource.setrlimit(resource.RLIMIT_NPROC, (8, 8))
    room = os.statvfs("/tmp")
    resource.setrlimit(resource.RLIMIT_FSIZE, (room.f_blocks * room.f_frsize,) * 2)
    request = json.loads(sys.stdin.buffer.readline())
    source = [path]
    if request["password"] is not None:
        with open(SECRET, "w", encoding="utf-8") as file:
            file.write(request["password"])
        source.append("--password-file=" + SECRET)
    return request, source


def main(path):
    """Does what the input asks for."""
    request, source = begun(path)
    source, packing = unpacked(source)
    if request.get("hidden"):
        print(json.dumps({"hidden": sorted({page for pages in hidden(source).values() for page in pages})}))
        return
    if request.get("flat"):
        flattened(source)
        with open(FLAT, "rb") as file:
            shutil.copyfileobj(file, sys.stdout.buffer)
        return
    pages = request["pages"]
    if "pictures" in request:
        bare(source, packing, pages, {picture[0]: picture for picture in request["pictures"]})
        return
    turns = {turn: ",".join(str(at) for at, (_, own) in enumerate(pages, 1) if own == turn) for turn in (90, 180, 270)}
    qpdf(*source, *bookmarks(source, {page for page, _ in pages}),
         # Otherwise a drawing that a page only names would keep what was on another.
         "--remove-unreferenced-resources=yes", "--pages", ".", ",".join(str(page + 1) for page, _ in pages), "--",
         *(f"--rotate=+{turn}:{places}" for turn, places in turns.items() if places), *packing, "-")


if __name__ == "__main__":
    main(sys.argv[1])
