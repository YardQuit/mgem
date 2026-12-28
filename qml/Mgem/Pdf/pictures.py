# SPDX-License-Identifier: GPL-3.0-or-later
"""Works on pages as pictures: puts black on them, and tells whether two documents look the same."""
import math
import os
import threading
from concurrent.futures import FIRST_EXCEPTION, ThreadPoolExecutor, wait

import cairo

from sandbox import Refused

# Points in a picture, 4 bytes each.
MOST_SHOWN = 40_000_000
# How sharp a page is that becomes a picture, in points of the picture to one of the page: 200 to an inch.
SHARP = 200 / 72
# How far black goes beyond an area, in points of the page. A slanted letter can reach out of its own.
BEYOND = 1
# Points of the longer side of a page when it is compared, and pairs of documents that are drawn at once.
COMPARED = 900
PAIRS = max(1, min(4, (os.cpu_count() or 1) // 2))
# How much a part of 4 by 4 points can differ, of 255, when a page has become a picture and its edges are softer.
SOFT = 40


def pictured(shown):
    """Returns how many points wide and high the picture of a page of this size is, when it becomes one."""
    sharp = min(SHARP, math.sqrt(MOST_SHOWN / (shown[0] * shown[1])), 60_000 / max(shown))
    return [max(1, math.floor(side * sharp)) for side in shown]


def blackened(data, size, shown, black, beyond=BEYOND):
    """Returns the points of a page, of 4 bytes each, with these areas of the page in black, and so far beyond them."""
    width, height = size
    points = bytearray(data)
    across, down = width / shown[0], height / shown[1]
    for left, top, wide, high in black:
        start, end = (max(0, min(width, side)) for side in (math.floor((left - beyond) * across),
                                                            math.ceil((left + wide + beyond) * across)))
        line = bytes(4 * max(0, end - start))
        for row in range(max(0, math.floor((top - beyond) * down)),
                         min(height, math.ceil((top + high + beyond) * down))):
            points[(row * width + start) * 4:(row * width + start) * 4 + len(line)] = line
    return points


def softened(points, size):
    """Returns a picture of a quarter of the width and height."""
    small = cairo.ImageSurface(cairo.FORMAT_RGB24, max(1, size[0] // 4), max(1, size[1] // 4))
    context = cairo.Context(small)
    context.scale(small.get_width() / size[0], small.get_height() / size[1])
    context.set_source_surface(cairo.ImageSurface.create_for_data(points, cairo.FORMAT_RGB24, *size, size[0] * 4))
    context.paint()
    return small


def alike(one, other, size):
    """Returns whether two pictures show the same, but for how soft the edges are."""
    if one == other:
        return True
    small = softened(one, size)
    context = cairo.Context(small)
    context.set_operator(cairo.OPERATOR_DIFFERENCE)
    context.set_source_surface(softened(other, size))
    context.paint()
    small.flush()
    data = bytes(small.get_data())
    # The fourth of the bytes of a point means nothing.
    return max(max(data[part::4]) for part in range(3)) <= SOFT


class Comparison:
    """Compares a document as it is shown with one that was made of it, page by page. Both are given as pairs of
    sandboxes where they are open. The pages have these sizes, and those of the new document can have these areas in
    black, by page. Where a signature is seen, as signing.py has it, they are not to be the same."""

    def __init__(self, pairs, pages, black, seen):
        self.pairs, self.pages, self.black, self.seen = pairs, pages, black, seen
        self.lock, self.ended = threading.Lock(), False
        # The numbers of the pages that are left, and how many are done.
        self.left, self.done = iter(range(len(pages))), 0

    def wanted(self, page, size, printed):
        """Returns what a sandbox is asked for to draw a page."""
        # The signs of notes are not in a document with black areas.
        return {"page": page, "width": size[0], "height": size[1], "printed": printed, "signs": not self.black}

    def same(self, old, new, *wanted):
        """Returns whether both draw a page the same to the last point. Handing over the pictures takes much longer
        than drawing them, and a sandbox that would lie about this could do so about the picture."""
        one, other = (sandbox.ask({"do": "digest", **self.wanted(*wanted)})[0].get("digest") for sandbox in (old, new))
        return isinstance(one, str) and one == other

    def drawn(self, sandbox, page, size, printed):
        """Returns the picture of a page."""
        data = sandbox.ask({"do": "draw", **self.wanted(page, size, printed)}, size[0] * size[1] * 4)[1]
        if len(data) != size[0] * size[1] * 4:
            raise Refused("broken")
        # The fourth byte of a point is not always the same.
        points = bytearray(data)
        points[3::4] = bytes(size[0] * size[1])
        return points

    def page(self, old, new, page):
        """Refuses a page that does not look the same in both."""
        shown = self.pages[page]
        # A page that became a picture is the same only as large as that is.
        size = pictured(shown) if self.black else [max(1, round(side * COMPARED / max(shown))) for side in shown]
        # Of a document with black areas nothing is kept that is only printed.
        special = self.black.get(page) or self.seen and self.seen["page"] == page
        for printed in (False,) if self.black else (False, True):
            if not special and self.same(old, new, page, size, printed):
                continue
            one, other = (self.drawn(sandbox, page, size, printed) for sandbox in (old, new))
            areas = self.black.get(page, ())
            if areas:
                if blackened(other, size, shown, areas, -2) != other:
                    raise Refused("unsigned")
                one, other = (blackened(picture, size, shown, areas, 3) for picture in (one, other))
            if self.seen and self.seen["page"] == page:
                without = [blackened(picture, size, shown, [self.seen["area"]], 2) for picture in (one, other)]
                if one == other:
                    raise Refused("unseen")
                one, other = without
            if one != other and not (self.black and alike(one, other, size)):
                raise Refused("unsigned")

    def work(self, old, new):
        """Compares pages until none is left."""
        while True:
            with self.lock:
                page = None if self.ended else next(self.left, None)
            if page is None:
                return
            self.page(old, new, page)
            with self.lock:
                self.done += 1

    def run(self, step):
        """Refuses the new document if any page does not look the same. Meanwhile it calls a function with the part
        that is done, up to 1, which can end it all by what it raises."""
        with ThreadPoolExecutor(len(self.pairs)) as threads:
            works = [threads.submit(self.work, *pair) for pair in self.pairs]
            try:
                left = works
                while left:
                    ready, left = wait(left, 0.2, FIRST_EXCEPTION)
                    for one in ready:
                        one.result()
                    step(self.done / len(self.pages))
            except BaseException:
                with self.lock:
                    self.ended = True
                # A page can take long, and nobody waits for it any more.
                for sandbox in (one for pair in self.pairs for one in pair):
                    sandbox.kill()
                raise
