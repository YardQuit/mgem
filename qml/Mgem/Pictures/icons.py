#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads the icons of programs in the sandbox for pictures, for background.py and ProgramPictures.qml:

    icons.py FOLDER files NAME PATH...     the first of these files that can be read, or else the icon of this name in
                                           the icon theme, which can be empty
    icons.py FOLDER sent WIDTH HEIGHT      what comes by standard input: opacity, red, green and blue of each point
    icons.py FOLDER all                    many, which come by standard input as a list in JSON: each is a name in the
                                           icon theme or a whole path

It writes a PNG into FOLDER, which is for these alone, and prints its name, and after a space that of the icon when it
is from the icon theme. The name of the PNG goes by what is in the picture, so the same one is there at once, and
another one under the same path is seen. The sandbox gets only the bytes, so a drawing that names other files does not
reach them. It ends by itself when it takes too long, such as for a pipe.

For "all" it prints a line for each that can be read, its place in the list and the name of the PNG, those that are
there from before first. Several processes do it, which end with this one. Only the icons in /usr are read together: a
drawing that took over its reader could change those that are read after it. One that takes long waits for all others
and is tried once more. After a minute it ends with what it has."""
import collections
import ctypes
import hashlib
import io
import json
import mmap
import os
import resource
import signal
import sys
import traceback

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [os.path.join(HERE, "../Keys"), HERE]
sys.dont_write_bytecode = True
import keeping  # noqa: E402
import read  # noqa: E402
import theme  # noqa: E402
from read import GdkPixbuf, GLib, Gly  # noqa: E402

# Seconds, bytes of memory for this program and for the reader each, and points in a picture. The reader of drawings
# takes room for a thread of each processor and does not start with half of that.
PATIENCE, MOST_MEMORY, MOST_POINTS = 5, 2_000_000_000, 4_000_000
# The largest that an icon is shown, in points of the screen: in the menu bar, and for "all" 96 at three times the size.
SIDE, LARGE_SIDE = 96, 288
# For "all": seconds for an icon at first, when it is tried once more, and for all together; and processes at a time.
AT_FIRST, LATER, LIMIT, AT_ONCE = 0.5, 5, 60, 3
# Has the kernel end a process with its parent.
PR_SET_PDEATHSIG = 1
# What has become of an icon. One without a file stays at 0.
BEGUN, WAITS, DONE = 1, 2, 3


def themed(icon, *forms):
    """Yields the files that an icon of the theme can have in its forms, the best first, each with the name of the
    icon."""
    return ((path, icon) for form in forms for path in theme.files(form, SIDE))


def first(files):
    """Returns the bytes of the first of the files that can be read, and what stands beside it."""
    for path, icon in files:
        try:
            return keeping.read(path), icon
        except keeping.Refused:
            continue
    sys.exit(1)


def drawn(folder, data, side, packing=0, make=True):
    """Returns the name of the PNG of a picture. One that is not there is made, in the sandbox, or None is returned."""
    key = hashlib.sha256(data).hexdigest()
    path = folder.find(key)
    if not path and make:
        path = folder.make(key, *read.read(Gly.Loader.new_for_bytes(GLib.Bytes.new(data)), (side, side), False,
                                           MOST_POINTS), packing)
    return path and os.path.basename(path)


def begin(work, *given):
    """Does something in a process of its own, which ends with this one, and returns its number. After a fault, which it
    prints, that process ends with 1."""
    parent = os.getpid()
    child = os.fork()
    if child:
        return child
    try:
        ctypes.CDLL(None).prctl(PR_SET_PDEATHSIG, signal.SIGKILL)
        if os.getppid() == parent:
            work(*given)
    except BaseException:
        traceback.print_exc()
        os._exit(1)
    os._exit(0)


def readable(path):
    """Returns whether a file can be read and is not too large."""
    try:
        keeping.read(path)
    except keeping.Refused:
        return False
    return True


def place_of(icon):
    """Returns the file of an icon, or None, and whether it is in /usr, where only an administrator puts files. Nothing
    is asked about a path elsewhere, which can be on a server that does not answer."""
    if icon.startswith("/"):
        path = os.path.normpath(icon)
    elif icon and "/" not in icon:
        path = next(filter(readable, theme.files(icon, LARGE_SIDE)), None)
    else:
        path = None
    try:
        return path, bool(path) and path.startswith("/usr/") and os.path.realpath(path).startswith("/usr/")
    # No file has such a name.
    except ValueError:
        return None, False


def show(folder, path, place, state, make, patience):
    """Prints the picture of an icon, if it is there or can be made. What has become of it is written at its place in
    "state", which the parent sees too. When it takes longer than its patience, this process ends."""
    state[place] = BEGUN
    signal.setitimer(signal.ITIMER_REAL, patience)
    try:
        name = drawn(folder, keeping.read(path), LARGE_SIDE, 1, make)
        if name:
            print(place, name, flush=True)
        state[place] = DONE if name else WAITS
    # What cannot be read ends a program that is for that alone.
    except (SystemExit, keeping.Refused, GLib.GError, OSError):
        state[place] = DONE
    signal.setitimer(signal.ITIMER_REAL, 0)


def look(folder, icons, places, state, writing):
    """Finds the files of icons, writes for each a line with what place_of() returns, and shows those that are kept."""
    with open(writing, "w", encoding="utf-8") as told:
        for place in places:
            found = place_of(icons[place])
            print(json.dumps(found), file=told, flush=True)
            if found[0]:
                show(folder, found[0], place, state, False, AT_FIRST)


def looked_up(folder, icons, state):
    """Does look() for all icons and returns what it writes. It has a process of its own, since GLib begins threads for
    the icon theme, and one that has threads cannot be copied safely."""
    found, before = [], -1
    # Another one goes on where one has ended.
    while before < len(found) < len(icons):
        before = len(found)
        reading, writing = os.pipe()
        child = begin(look, folder, icons, range(before, len(icons)), state, writing)
        os.close(writing)
        with open(reading, encoding="utf-8") as file:
            found += map(json.loads, file)
        os.waitpid(child, 0)
    return found


def make(folder, files, places, state, patience):
    for place in places:
        show(folder, files[place], place, state, True, patience)


def every(folder, icons):
    """Prints the pictures of many icons."""
    signal.alarm(LIMIT)
    state = mmap.mmap(-1, len(icons) + 1)
    found = looked_up(folder, icons, state)
    files = [path for path, _ in found]
    # The places of icons for a process each, and whether they are tried for the last time.
    together = [place for place, (_, system) in enumerate(found) if system and state[place] == WAITS]
    jobs = collections.deque([(together, False)] if together else [])
    jobs.extend(([place], False) for place, (_, system) in enumerate(found) if not system and state[place] == WAITS)
    jobs.extend(([place], True) for place in range(len(found)) if state[place] == BEGUN)
    busy = {}
    while jobs or busy:
        while jobs and len(busy) < AT_ONCE:
            places, last = job = jobs.popleft()
            busy[begin(make, folder, files, places, state, LATER if last else AT_FIRST)] = job
        places, last = busy.pop(os.wait()[0])
        # It has ended with one of them, and the others are still to come.
        if rest := [place for place in places if state[place] == WAITS]:
            jobs.appendleft((rest, last))
        if not last:
            jobs.extend(([place], True) for place in places if state[place] == BEGUN)


def packed(width, height, sent):
    """Returns the points that a program sent as a PNG."""
    data = bytearray(len(sent))
    for place, part in enumerate((1, 2, 3, 0)):
        data[place::4] = sent[part::4]
    file = io.BytesIO()
    read.write_png(file, GdkPixbuf.Pixbuf.new_from_bytes(GLib.Bytes.new(bytes(data)), GdkPixbuf.Colorspace.RGB, True, 8,
                                                         width, height, width * 4))
    return file.getvalue()


def main(path, kind, *given):
    resource.setrlimit(resource.RLIMIT_AS, (MOST_MEMORY, MOST_MEMORY))
    folder = read.Folder(path)
    if kind == "all":
        folder.tidy()
        every(folder, json.loads(sys.stdin.readline()))
        return
    signal.alarm(PATIENCE)
    if kind == "files":
        name, *paths = given
        # One in a single colour is wanted most.
        forms = dict.fromkeys((name.removesuffix("-symbolic") + "-symbolic", name))
        data, icon = first([*((path, "") for path in paths), *(themed(name, *forms) if name else ())])
    else:
        data, icon = packed(*map(int, given), sys.stdin.buffer.read()), ""
    print(drawn(folder, data, SIDE), icon)
    folder.tidy()


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (GLib.GError, OSError) as error:
        print(str(error)[:200], file=sys.stderr)
        sys.exit(1)
