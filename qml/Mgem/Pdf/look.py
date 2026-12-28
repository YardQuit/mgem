#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draws what is seen of a signature on a page. signing.py runs this in a sandbox that has nothing of the PDF, and
nothing else should.

    look.py

The input is one line of JSON with the "area" of the signature, the "lines" of text in the area "words" and, unless
"ink" is null, a drawing as in read.py. All areas are in points from the upper left corner of the page as it is seen.
The output is the content of a drawing, as a PDF has it, counted from the lower left corner of the area."""
import json
import sys

import cairo
import gi

# Where signing.py puts the other script. Python leaves out the folder of a script with -I.
sys.path.insert(0, "/run")
sys.dont_write_bytecode = True
from rewrite import penned  # noqa: E402

gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Pango, PangoCairo  # noqa: E402

# How the content of a page draws the parts of an outline.
OUTLINE = {cairo.PATH_MOVE_TO: "m", cairo.PATH_LINE_TO: "l", cairo.PATH_CURVE_TO: "c", cairo.PATH_CLOSE_PATH: "h"}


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


def main():
    """Draws what the input asks for."""
    request = json.loads(sys.stdin.buffer.readline())
    left, top, _, high = request["area"]

    def within(area):
        """Returns an area of the page as it is counted in the drawing."""
        return [area[0] - left, high - (area[1] - top) - area[3], area[2], area[3]]

    content = outline(request["lines"], within(request["words"]))
    if request["ink"]:
        x, y, wide, tall = within(request["ink"]["area"])
        content += " " + penned([[(x + right * wide, y + (1 - down) * tall) for right, down in stroke]
                                 for stroke in request["ink"]["strokes"]], request["ink"]["line"])
    print(content, end="")


if __name__ == "__main__":
    main()
