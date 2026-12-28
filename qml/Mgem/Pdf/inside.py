#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads one PDF with poppler. read.py runs this in a sandbox, and nothing else should.

    inside.py PATH
    inside.py PATH write

Each line of the input is a request as JSON, and each has one answer: a line
of JSON, after which come as many bytes as its "bytes" says. Places are in points from the upper
left corner of a page. What the requests are is told in read.py, which passes them on.

With "write" the input is one line, {"password": ..., "changes": [...]}, and the output is the PDF with its
form filled in and its marks made so, with the same password. When it fails, the exit status is not 0."""
import ctypes
import hashlib
import json
import os
import resource
import shutil
import sys
import unicodedata

import cairo
import gi

gi.require_version("Poppler", "0.18")
from gi.repository import GLib, Poppler  # noqa: E402

STYLES = {"letters": Poppler.SelectionStyle.GLYPH, "words": Poppler.SelectionStyle.WORD,
          "lines": Poppler.SelectionStyle.LINE}
TEXTS = {Poppler.FormTextType.NORMAL: "text", Poppler.FormTextType.MULTILINE: "lines"}
BUTTONS = {Poppler.FormButtonType.CHECK: "check", Poppler.FormButtonType.RADIO: "radio",
           Poppler.FormButtonType.PUSH: "push"}
# The marks on a page that are told and changed: notes, drawings by hand, and what stands out in the text.
MARKS = {Poppler.AnnotType.TEXT: "note", Poppler.AnnotType.HIGHLIGHT: "highlight",
         Poppler.AnnotType.UNDERLINE: "underline", Poppler.AnnotType.SQUIGGLY: "underline",
         Poppler.AnnotType.STRIKE_OUT: "strikeout", Poppler.AnnotType.INK: "ink"}
FIXED = Poppler.AnnotFlag.READ_ONLY | Poppler.AnnotFlag.LOCKED | Poppler.AnnotFlag.LOCKED_CONTENTS
# The width and height of the sign of a note.
SIGN = 24
# Quotes and hyphens as they are typed, and as they are often printed.
PLAIN = str.maketrans("\u2018\u2019\u201c\u201d\u2010\u2011", "\'\'\"\"--")
CURLY = str.maketrans("\'-", "\u2019\u2010")
# Where a document is written before it goes out. poppler needs a file that it can go back and forth in.
WRITTEN = "/tmp/written.pdf"


def letters(text):
    """Returns a text without what can differ in how it is set: spaces, ends of lines, hyphens, quotes and case."""
    text = unicodedata.normalize("NFKC", text).translate(PLAIN).casefold()
    return "".join(letter for letter in text if letter.isprintable() and letter not in " -")


def lengths(area, high):
    """Returns an area of poppler's, which counts from the foot of a page, as [x, y, width, height]."""
    return [area.x1, high - area.y2, area.x2 - area.x1, area.y2 - area.y1]


def sides(area):
    """Returns the sides of an area of poppler's, to tell it from others."""
    return tuple(round(side, 2) for side in (area.x1, area.y1, area.x2, area.y2))


def corners(left, foot, right, top):
    """Returns the area between these sides as poppler wants it."""
    area = Poppler.Rectangle()
    area.x1, area.y1, area.x2, area.y2 = left, foot, right, top
    return area


def quad(area):
    """Returns the four corners of an area, in the order of a PDF: the upper ones first."""
    found = Poppler.Quadrilateral()
    # Set whole, as what is read from it is a copy.
    for name, x, y in (("p1", area.x1, area.y2), ("p2", area.x2, area.y2), ("p3", area.x1, area.y1),
                       ("p4", area.x2, area.y1)):
        point = Poppler.Point()
        point.x, point.y = x, y
        setattr(found, name, point)
    return found


def coloured(*parts):
    """Returns a colour by how much it has of red, green and blue, each up to 65535."""
    colour = Poppler.Color()
    colour.red, colour.green, colour.blue = parts
    return colour


class Spot(ctypes.Structure):
    """A PopplerPoint."""

    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]


def draw_lines(mark, strokes):
    """Gives a drawing its lines, each a list of [x, y] on the page as it is seen, counted from its foot. poppler's own
    interface for Python takes a line of one point only, and frees that twice."""
    poppler, glib = ctypes.CDLL("libpoppler-glib.so.8"), ctypes.CDLL("libglib-2.0.so.0")
    make, copy, put = poppler.poppler_path_new_from_array, glib.g_memdup2, poppler.poppler_annot_ink_set_ink_list
    make.restype = copy.restype = ctypes.c_void_p
    make.argtypes = copy.argtypes = [ctypes.c_void_p, ctypes.c_size_t]
    put.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t]
    paths = (ctypes.c_void_p * len(strokes))()
    for at, stroke in enumerate(strokes):
        spots = (Spot * len(stroke))(*stroke)
        # The path takes its points over, and has to be able to free them.
        paths[at] = make(copy(spots, ctypes.sizeof(spots)), len(stroke))
    # The hash of an object of GLib is its address.
    put(hash(mark), paths, len(strokes))
    for path in paths:
        poppler.poppler_path_free(ctypes.c_void_p(path))


def text_field(field):
    """Returns the facts of a field to write in."""
    kind = field.text_get_text_type()
    facts = {"kind": "secret" if field.text_is_password() else TEXTS.get(kind, "text"),
             "value": field.text_get_text() or "", "most": field.text_get_max_len(), "size": field.get_font_size()}
    # One for the name of a file would send that file along.
    return facts if kind in TEXTS else {**facts, "fixed": True}


def button_field(field):
    """Returns the facts of a box to tick, or of a button."""
    return {"kind": BUTTONS[field.button_get_button_type()], "value": field.button_get_state()}


def choice_field(field):
    """Returns the facts of a field with choices. Its value is the places of those that are chosen, or a text of
    one's own."""
    places = range(field.choice_get_n_items())
    chosen = [place for place in places if field.choice_is_item_selected(place)]
    own = field.choice_is_editable()
    return {"kind": "choice", "choices": [field.choice_get_item(place) or "" for place in places],
            "several": field.choice_can_select_multiple(), "own": own, "size": field.get_font_size(),
            "value": chosen if chosen or not own else field.choice_get_text() or ""}


# What tells the facts of each kind of field. Places for signatures are not among them.
FIELDS = {Poppler.FormFieldType.TEXT: text_field, Poppler.FormFieldType.BUTTON: button_field,
          Poppler.FormFieldType.CHOICE: choice_field}


class Reader:
    """The file, once it is open. A method for each request."""

    def __init__(self, path):
        self.path = path
        self.document = self.password = None
        # By page, for each of its marks whether it is loose, as loose_on() tells.
        self.loose = {}

    def read(self, password):
        """Returns the document as the file has it."""
        return Poppler.Document.new_from_fd(os.open(self.path, os.O_RDONLY), password)

    def open(self, password=None):
        """Opens the document, and returns the sizes of its pages and its title."""
        try:
            self.document, self.password, self.loose = self.read(password), password, {}
        except GLib.GError as error:
            locked = error.matches(Poppler.error_quark(), Poppler.Error.ENCRYPTED)
            return {"problem": "password" if locked else "broken"}
        pages = (self.document.get_page(number) for number in range(self.document.get_n_pages()))
        # A page that is broken keeps its place, with the size of a letter.
        return {"pages": [list(page.get_size()) if page else [612, 792] for page in pages],
                "title": self.document.get_title() or ""}

    def draw(self, page, width, height, signs=True, printed=False):
        """Returns a page as points of 4 bytes, from the top row down, as it is seen or as it is printed. Without
        signs, those of notes and of attached files are not on it, nor in what is drawn later."""
        page = self.document.get_page(page)
        for entry in [] if signs else page.get_annot_mapping():
            if entry.annot.get_annot_type() in (Poppler.AnnotType.TEXT, Poppler.AnnotType.FILE_ATTACHMENT):
                entry.annot.set_flags(entry.annot.get_flags() | Poppler.AnnotFlag.HIDDEN)
        surface = cairo.ImageSurface(cairo.FORMAT_RGB24, width, height)
        context = cairo.Context(surface)
        context.set_source_rgb(1, 1, 1)
        context.paint()
        size = page.get_size()
        context.scale(width / size[0], height / size[1])
        if printed:
            page.render_for_printing(context)
        else:
            page.render(context)
        surface.flush()
        return {}, surface.get_data()

    def digest(self, *wanted, **named):
        """Returns the SHA-256 of what draw() gives, for comparing pages without handing them over."""
        return {"digest": hashlib.sha256(self.draw(*wanted, **named)[1]).hexdigest()}

    def has(self, kind):
        """Returns whether the document has anything for an iterator of this kind."""
        try:
            return kind.new(self.document) is not None
        except TypeError:
            # What Python makes of none.
            return False

    def traces(self, pages):
        """Returns what the document has besides its pages, and besides a picture on those with these numbers. What
        there is of each kind is told by a word."""
        document = self.document
        found = [name for name in ("title", "author", "subject", "keywords", "creator", "producer", "metadata")
                 if getattr(document, "get_" + name)()]
        found += [name for name, there in (
            ("files", document.has_attachments()), ("scripts", document.has_javascript()),
            ("bookmarks", self.has(Poppler.IndexIter)), ("layers", self.has(Poppler.LayersIter)),
            ("structure", self.has(Poppler.StructureElementIter))) if there]
        for number in range(document.get_n_pages()):
            page = document.get_page(number)
            if page and page.get_form_field_mapping():
                found.append("fields")
            kinds = {entry.annot.get_annot_type() for entry in page.get_annot_mapping()} if page else set()
            if kinds - {Poppler.AnnotType.LINK} or kinds and number in pages:
                found.append("marks")
            if number in pages and (not page or page.get_text()):
                found.append("text")
        return {"traces": found}

    def links(self, page):
        """Returns where the links of a page are, and what they do as far as that is known here."""
        page = self.document.get_page(page)
        high = page.get_size()[1]
        found = []
        for link in page.get_link_mapping():
            area, action = link.area, link.action
            entry = {"area": lengths(area, high)}
            if action.type == Poppler.ActionType.URI:
                entry["uri"] = action.uri.uri or ""
            elif action.type == Poppler.ActionType.GOTO_DEST:
                entry.update(self.place(action.goto_dest.dest))
            elif action.type == Poppler.ActionType.NAMED:
                entry["named"] = action.named.named_dest or ""
            found.append(entry)
        return {"links": found}

    def place(self, target):
        """Returns the page and the height on it that a link leads to, or nothing when there is none."""
        if target and target.type == Poppler.DestType.NAMED:
            target = self.document.find_dest(target.named_dest)
        if not target or not 1 <= target.page_num <= self.document.get_n_pages():
            return {}
        high = self.document.get_page(target.page_num - 1).get_size()[1]
        # Its change_top is never set in Python. A place without a height has 0, the foot of the page.
        return {"page": target.page_num - 1, "top": max(0, high - target.top) if target.top > 0 else 0}

    def select(self, page, start, end, style):
        """Returns the text from one place to another, and where it is."""
        page = self.document.get_page(page)
        area = corners(*start, *end)
        region = page.get_selected_region(1.0, STYLES[style], area)
        parts = (region.get_rectangle(number) for number in range(region.num_rectangles()))
        return {"text": page.get_selected_text(STYLES[style], area) or "",
                "areas": [[part.x, part.y, part.width, part.height] for part in parts]}

    def find(self, page, text):
        """Returns the places where a text is on a page, with either form of quotes and hyphens. One that goes over the
        end of a line has an area for each. Whether there can be "more" is told too: words that stand on the page in a
        way that poppler does not find, or without a size."""
        page = self.document.get_page(page)
        high = page.get_size()[1]
        places = {}
        for words in dict.fromkeys((text, text.translate(PLAIN), text.translate(CURLY))):
            goes_on = False
            for area in page.find_text_with_options(words, Poppler.FindFlags.DEFAULT | Poppler.FindFlags.MULTILINE):
                if not goes_on:
                    place = []
                place.append(lengths(area, high))
                goes_on = area.find_get_match_continued()
                if not goes_on:
                    places[json.dumps([[round(side) for side in one] for one in place])] = place
        whole = [place for place in places.values() if all(wide > 0 and tall > 0 for _, _, wide, tall in place)]
        wanted = letters(text)
        return {"places": list(places.values()),
                "more": bool(wanted) and letters(page.get_text() or "").count(wanted) > len(whole)}

    def fields(self, page):
        """Returns the fields of the form on a page, in the order of the document."""
        page = self.document.get_page(page)
        high = page.get_size()[1]
        # poppler gives the place of a field as if the page were not turned, and that of its note as it is seen.
        seen = {}
        for note in page.get_annot_mapping():
            if note.annot.get_annot_type() == Poppler.AnnotType.WIDGET:
                seen[sides(note.annot.get_rectangle())] = lengths(note.area, high)
        found = [{**self.described(entry.field), "area": seen[sides(entry.area)]}
                 for entry in page.get_form_field_mapping()
                 if entry.field.get_field_type() in FIELDS and sides(entry.area) in seen]
        return {"fields": found[::-1]}

    def marked(self, page):
        """Returns the marks on a page that can be seen, as poppler has them."""
        return [entry for entry in page.get_annot_mapping()
                if entry.annot.get_annot_type() in MARKS and not entry.annot.get_flags() & Poppler.AnnotFlag.HIDDEN]

    def loose_on(self, page):
        """Returns for each mark on a page whether it is written into the page's list, and is no object of its own.
        poppler takes such a one for changed or removed, and then leaves it in the file as it was. It does not tell
        them apart, so this is tried on a second copy of the document, before the first change to the page."""
        number = page.get_index()
        if number not in self.loose:
            twin = self.read(self.password).get_page(number)
            marks = self.marked(twin)
            for entry in marks:
                twin.remove_annot(entry.annot)
            self.loose[number] = [False] * len(marks)
            if self.marked(twin):
                twin = self.read(self.password).get_page(number)
                for place in reversed(range(len(marks))):
                    left = self.marked(twin)
                    twin.remove_annot(left[place].annot)
                    self.loose[number][place] = len(self.marked(twin)) == len(left)
        return self.loose[number]

    def marks(self, page):
        """Returns the marks on a page. They are counted from 0 in this order."""
        page = self.document.get_page(page)
        wide, high = page.get_size()

        def inside(area):
            """Returns the part of an area that is on the page."""
            left, top, width, height = area
            ends = [max(0, min(most, end)) for end, most in ((left, wide), (top, high), (left + width, wide),
                                                             (top + height, high))]
            return [ends[0], ends[1], ends[2] - ends[0], ends[3] - ends[1]]

        return {"marks": [{"kind": MARKS[entry.annot.get_annot_type()], "area": inside(lengths(entry.area, high)),
                           "text": entry.annot.get_contents() or "",
                           "fixed": loose or bool(entry.annot.get_flags() & FIXED)}
                          for entry, loose in zip(self.marked(page), self.loose_on(page))]}

    def filled(self, fields):
        """Returns what is in the fields with these numbers."""
        return {"values": [self.described(self.document.get_form_field(field))["value"] for field in fields]}

    def described(self, field):
        """Returns what a field is and what is in it."""
        return {"field": field.get_id(), "name": field.get_alternate_ui_name() or field.get_partial_name() or "",
                "fixed": field.is_read_only(), **FIELDS[field.get_field_type()](field)}

    def fill(self, changes):
        """Puts something in fields and makes marks, one after the other."""
        for change in changes:
            if isinstance(change, dict):
                {"highlight": self.highlight, "note": self.note, "ink": self.ink, "text": self.reword,
                 "remove": self.remove}[change.pop("mark")](**change)
                continue
            number, value = change
            field = self.document.get_form_field(number)
            kind = field.get_field_type()
            if kind == Poppler.FormFieldType.TEXT:
                field.text_set_text(value)
            elif kind == Poppler.FormFieldType.BUTTON:
                field.button_set_state(value)
            elif isinstance(value, str):
                field.choice_set_text(value)
            else:
                field.choice_unselect_all()
                for item in value:
                    field.choice_select_item(item)
        return {}

    def highlight(self, parts, style, text):
        """Highlights the lines of text between two places, on each of the pages. The words belong to the first. Where
        there is no text to highlight, they become a note."""
        found = False
        for part in parts:
            page = self.document.get_page(part["page"])
            high = page.get_size()[1]
            # What select() uses cuts lines that touch into strips. Only this one, though older, tells whole lines.
            lines = [corners(line.x1, high - line.y2, line.x2, high - line.y1) for line in page.get_selection_region(
                1.0, STYLES[style], corners(*part["start"], *part["end"])) if line.x2 > line.x1 and line.y2 > line.y1]
            if not lines:
                continue
            around = corners(min(line.x1 for line in lines), min(line.y1 for line in lines),
                             max(line.x2 for line in lines), max(line.y2 for line in lines))
            self.add(page, Poppler.AnnotTextMarkup.new_highlight(self.document, around, [quad(line) for line in lines]),
                     "" if found else text)
            found = True
        if not found:
            if not text:
                raise ValueError("no text")
            self.note(parts[0]["page"], parts[0]["start"], text)

    def note(self, page, at, text):
        """Puts a note on a page, with the upper left corner of its sign at a place, or as near as it fits."""
        page = self.document.get_page(page)
        wide, high = page.get_size()
        left, top = (max(0, min(place, most - SIGN)) for place, most in zip(at, (wide, high)))
        mark = Poppler.AnnotText.new(self.document, corners(left, high - top - SIGN, left + SIGN, high - top))
        mark.set_icon("Note")
        self.add(page, mark, text)

    def ink(self, page, area, strokes, line):
        """Draws with a pen in an area of a page. The points of its strokes are parts of the area, from 0 to 1."""
        page = self.document.get_page(page)
        left, top, wide, tall = area
        high = page.get_size()[1]
        mark = Poppler.AnnotInk.new(self.document, corners(left, high - top - tall, left + wide, high - top))
        mark.set_border_width(line)
        # Otherwise it is seen and not printed.
        mark.set_flags(Poppler.AnnotFlag.PRINT)
        self.add(page, mark, "", (0, 0, 0))
        # Only on the page poppler knows how that is turned.
        draw_lines(mark, [[(left + x * wide, high - top - y * tall) for x, y in stroke] for stroke in strokes])

    def add(self, page, mark, text, colour=(65535, 60000, 0)):
        """Puts a new mark on a page."""
        loose = self.loose_on(page)
        mark.set_color(coloured(*colour))
        if text:
            mark.set_contents(text)
        page.add_annot(mark)
        loose.append(False)

    def firm(self, page, place):
        """Returns the mark at a place in the list of a page, if it is one that can be changed."""
        if self.loose_on(page)[place]:
            raise ValueError("a loose mark")
        return self.marked(page)[place].annot

    def reword(self, page, place, text):
        """Changes the words of a mark."""
        self.firm(self.document.get_page(page), place).set_contents(text)

    def remove(self, page, place):
        """Takes a mark away."""
        page = self.document.get_page(page)
        page.remove_annot(self.firm(page, place))
        del self.loose_on(page)[place]


def write(path):
    """Writes out the document with its form filled in and its marks."""
    request = json.loads(sys.stdin.buffer.readline())
    reader = Reader(path)
    if "problem" in reader.open(request["password"]):
        sys.exit(1)
    reader.fill(request["changes"])
    # Its save_to_fd leaves out the end of the file.
    reader.document.save("file://" + WRITTEN)
    with open(WRITTEN, "rb") as file:
        shutil.copyfileobj(file, sys.stdout.buffer)


def main(path, wish=""):
    """Answers until there are no more requests, or writes the document."""
    # The sandbox does not count these, and nothing here needs another program.
    resource.setrlimit(resource.RLIMIT_NPROC, (8, 8))
    if wish == "write":
        # No more than there is room for.
        room = os.statvfs("/tmp")
        resource.setrlimit(resource.RLIMIT_FSIZE, (room.f_blocks * room.f_frsize,) * 2)
        write(path)
        return
    # Nor a file.
    resource.setrlimit(resource.RLIMIT_FSIZE, (0, 0))
    reader = Reader(path)
    # What a library prints must not come between the answers.
    answers = os.fdopen(os.dup(1), "wb")
    os.dup2(2, 1)
    for line in sys.stdin.buffer:
        request = json.loads(line)
        name = request.pop("do")
        try:
            answer = getattr(reader, name)(**request)
        except (GLib.GError, AttributeError, LookupError, TypeError, ValueError, cairo.Error) as error:
            print(name, error, file=sys.stderr)
            answer = {"problem": "broken"}
        answer, data = answer if isinstance(answer, tuple) else (answer, b"")
        answers.write(json.dumps({**answer, "bytes": len(data)}).encode() + b"\n")
        answers.write(data)
        answers.flush()


if __name__ == "__main__":
    main(*sys.argv[1:])
