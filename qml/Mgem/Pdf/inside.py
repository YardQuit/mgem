#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads one PDF with poppler. read.py runs this in a sandbox, and nothing else should.

    inside.py FD

FD is the open file. Each line of the input is a request as JSON, and each has one answer: a line
of JSON, after which come as many bytes as its "bytes" says. Places are in points from the upper
left corner of a page. What the requests are is told in read.py, which passes them on."""
import json
import os
import sys

import cairo
import gi

gi.require_version("Poppler", "0.18")
from gi.repository import GLib, Poppler  # noqa: E402

STYLES = {"letters": Poppler.SelectionStyle.GLYPH, "words": Poppler.SelectionStyle.WORD,
          "lines": Poppler.SelectionStyle.LINE}


class Reader:
    """The file, once it is open. A method for each request."""

    def __init__(self, file):
        self.file = file
        self.document = None

    def open(self, password=None):
        try:
            self.document = Poppler.Document.new_from_fd(os.dup(self.file), password)
        except GLib.GError as error:
            return {"problem": "password" if error.matches(Poppler.error_quark(), Poppler.Error.ENCRYPTED) else "broken"}
        pages = (self.document.get_page(number) for number in range(self.document.get_n_pages()))
        # A page that is broken keeps its place, with the size of a letter.
        return {"pages": [list(page.get_size()) if page else [612, 792] for page in pages],
                "title": self.document.get_title() or ""}

    def draw(self, page, width, height):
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
        page = self.document.get_page(page)
        high = page.get_size()[1]
        found = []
        for link in page.get_link_mapping():
            area, action = link.area, link.action
            entry = {"area": [area.x1, high - area.y2, area.x2 - area.x1, area.y2 - area.y1]}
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
        page = self.document.get_page(page)
        area = Poppler.Rectangle()
        area.x1, area.y1, area.x2, area.y2 = *start, *end
        region = page.get_selected_region(1.0, STYLES[style], area)
        parts = (region.get_rectangle(number) for number in range(region.num_rectangles()))
        return {"text": page.get_selected_text(STYLES[style], area) or "",
                "areas": [[part.x, part.y, part.width, part.height] for part in parts]}

    def find(self, page, text):
        page = self.document.get_page(page)
        high = page.get_size()[1]
        return {"areas": [[area.x1, high - area.y2, area.x2 - area.x1, area.y2 - area.y1] for area in page.find_text(text)]}


def main(file):
    reader = Reader(file)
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
    main(int(sys.argv[1]))
