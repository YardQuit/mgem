#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads the icon of a background program in the sandbox for pictures, for background.py:

    picture.py FOLDER files NAME PATH...     the first of these files that can be read, or else the icon of this name in
                                             the icon theme, which can be empty
    picture.py FOLDER sent WIDTH HEIGHT      what comes by standard input: opacity, red, green and blue of each point

It writes a PNG into FOLDER, which is for these alone, and prints its name, and after a space that of the icon when
it is from the icon theme. The name of the PNG goes by what is in the picture, so the
same one is there at once, and another one under the same path is seen. The sandbox gets only the bytes, so a drawing
that names other files does not reach them. It ends by itself when it takes too long, such as for a pipe."""
import hashlib
import io
import os
import resource
import signal
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [os.path.join(HERE, "../Keys"), os.path.join(HERE, "../Pictures")]
sys.dont_write_bytecode = True
import keeping  # noqa: E402
import read  # noqa: E402
import theme  # noqa: E402
from read import GdkPixbuf, GLib, Gly  # noqa: E402

# Seconds, bytes of memory for this program and for the reader each, and points in a picture. The reader of drawings
# takes room for a thread of each processor and does not start with half of that.
PATIENCE, MOST_MEMORY, MOST_POINTS = 5, 2_000_000_000, 4_000_000
# The largest that an icon is shown, in points of the screen.
SIDE = 96


def first(name, *paths):
    """Returns the bytes of the first of the files that is there, and the name when it is an icon from the theme."""
    # One in a single colour is wanted most.
    themed = [(path, name) for one in dict.fromkeys((name.removesuffix("-symbolic") + "-symbolic", name)) if name
              for path in theme.files(one, SIDE)]
    for path, icon in [*((path, "") for path in paths), *themed]:
        try:
            return keeping.read(path), icon
        except keeping.Refused:
            continue
    sys.exit(1)


def packed(width, height, sent):
    """Returns the points that a program sent as a PNG."""
    data = bytearray(len(sent))
    for place, part in enumerate((1, 2, 3, 0)):
        data[place::4] = sent[part::4]
    file = io.BytesIO()
    read.write_png(file, GdkPixbuf.Pixbuf.new_from_bytes(GLib.Bytes.new(bytes(data)), GdkPixbuf.Colorspace.RGB, True, 8,
                                                         width, height, width * 4))
    return file.getvalue()


def main(folder, kind, *given):
    signal.alarm(PATIENCE)
    resource.setrlimit(resource.RLIMIT_AS, (MOST_MEMORY, MOST_MEMORY))
    data, icon = first(*given) if kind == "files" else (packed(*map(int, given), sys.stdin.buffer.read()), "")
    path = read.kept(folder, hashlib.sha256(data).hexdigest(), lambda: read.read(
        Gly.Loader.new_for_bytes(GLib.Bytes.new(data)), (SIDE, SIDE), False, MOST_POINTS))
    print(os.path.basename(path), icon)


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (GLib.GError, OSError) as error:
        print(str(error)[:200], file=sys.stderr)
        sys.exit(1)
