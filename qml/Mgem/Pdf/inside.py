#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads one PDF with poppler. read.py runs this in a sandbox, and nothing else should.

    inside.py PATH
    inside.py PATH write

Each line of the input is a request as JSON, and each has one answer: a line
of JSON, after which come as many bytes as its "bytes" says. Places are in points from the upper
left corner of a page. What the requests are is told in read.py, which passes them on.

With "write" the input is one line, {"password": ..., "changes": [...]}, and the output is the PDF with its
form filled in so, with the same password. When it fails, the exit status is not 0."""
import json
import os
import resource
import shutil
import sys

import cairo
import gi

gi.require_version("Poppler", "0.18")
from gi.repository import GLib, Poppler  # noqa: E402

STYLES = {"letters": Poppler.SelectionStyle.GLYPH, "words": Poppler.SelectionStyle.WORD,
          "lines": Poppler.SelectionStyle.LINE}
TEXTS = {Poppler.FormTextType.NORMAL: "text", Poppler.FormTextType.MULTILINE: "lines"}
BUTTONS = {Poppler.FormButtonType.CHECK: "check", Poppler.FormButtonType.RADIO: "radio",
           Poppler.FormButtonType.PUSH: "push"}
# Where a document is written before it goes out. poppler needs a file that it can go back and forth in.
WRITTEN = "/tmp/written.pdf"


def lengths(area, high):
    """Returns an area of poppler's, which counts from the foot of a page, as [x, y, width, height]."""
    return [area.x1, high - area.y2, area.x2 - area.x1, area.y2 - area.y1]


def sides(area):
    """Returns the sides of an area of poppler's, to tell it from others."""
    return tuple(round(side, 2) for side in (area.x1, area.y1, area.x2, area.y2))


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
        self.document = None

    def open(self, password=None):
        """Opens the document, and returns the sizes of its pages and its title."""
        try:
            self.document = Poppler.Document.new_from_fd(os.open(self.path, os.O_RDONLY), password)
        except GLib.GError as error:
            locked = error.matches(Poppler.error_quark(), Poppler.Error.ENCRYPTED)
            return {"problem": "password" if locked else "broken"}
        pages = (self.document.get_page(number) for number in range(self.document.get_n_pages()))
        # A page that is broken keeps its place, with the size of a letter.
        return {"pages": [list(page.get_size()) if page else [612, 792] for page in pages],
                "title": self.document.get_title() or ""}

    def draw(self, page, width, height):
        """Returns a page as points of 4 bytes, from the top row down."""
        page = self.document.get_page(page)
        surface = cairo.ImageSurface(cairo.FORMAT_RGB24, width, height)
        context = cairo.Context(surface)
        context.set_source_rgb(1, 1, 1)
        context.paint()
        size = page.get_size()
        context.scale(width / size[0], height / size[1])
        page.render(context)
        surface.flush()
        return {}, surface.get_data()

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
        area = Poppler.Rectangle()
        area.x1, area.y1, area.x2, area.y2 = *start, *end
        region = page.get_selected_region(1.0, STYLES[style], area)
        parts = (region.get_rectangle(number) for number in range(region.num_rectangles()))
        return {"text": page.get_selected_text(STYLES[style], area) or "",
                "areas": [[part.x, part.y, part.width, part.height] for part in parts]}

    def find(self, page, text):
        """Returns where a text is on a page."""
        page = self.document.get_page(page)
        high = page.get_size()[1]
        return {"areas": [lengths(area, high) for area in page.find_text(text)]}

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

    def filled(self, fields):
        """Returns what is in the fields with these numbers."""
        return {"values": [self.described(self.document.get_form_field(field))["value"] for field in fields]}

    def described(self, field):
        """Returns what a field is and what is in it."""
        return {"field": field.get_id(), "name": field.get_alternate_ui_name() or field.get_partial_name() or "",
                "fixed": field.is_read_only(), **FIELDS[field.get_field_type()](field)}

    def fill(self, changes):
        """Puts something in fields, one after the other."""
        for number, value in changes:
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


def write(path):
    """Writes out the document with its form filled in."""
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
        except (GLib.GError, AttributeError, TypeError, ValueError, cairo.Error) as error:
            print(name, error, file=sys.stderr)
            answer = {"problem": "broken"}
        answer, data = answer if isinstance(answer, tuple) else (answer, b"")
        answers.write(json.dumps({**answer, "bytes": len(data)}).encode() + b"\n")
        answers.write(data)
        answers.flush()


if __name__ == "__main__":
    main(*sys.argv[1:])
