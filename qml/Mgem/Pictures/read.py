#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads a picture with glycin, each in a sandbox of its own, for a program to show:

    read.py URI FOLDER WIDTH HEIGHT fit|cover

It writes a PNG into FOLDER and prints its path. The picture is made small enough to fit in
WIDTH x HEIGHT, or to just cover it, but never larger; a drawing (SVG) is drawn at that size.
The name ends with the size the picture has itself, as in "...-6000x4000.png". A picture that
was read before at that size, and has not changed since, is there at once. FOLDER is for this
alone: old files in it are taken away.

With --face it makes a new PNG of 192 x 192, for the picture of an account, from a square of a
picture. X, Y and SIDE are parts of its width, and nothing else that is in the file goes along:

    read.py --face URI FILE X Y SIDE

For one of MGEM's own drawings, whose SVG comes as standard input, FILE also says which it is:

    read.py --face - FILE NAME

It ends with 1 when the file cannot be read, 3 when glycin is missing, 4 when the picture is
too large and 5 when there is no room left in FOLDER. There is no reading without the sandbox."""
import contextlib
import errno
import glob
import hashlib
import os
import re
import resource
import signal
import stat
import struct
import sys
import zlib

try:
    import gi
    gi.require_version("Gly", "2")
    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf, Gio, GLib, Gly
except (ImportError, ValueError):
    sys.exit(3)

# Seconds, after which a file that keeps its reader busy is given up. The sandbox ends with us.
PATIENCE = 60
# Bytes, for this program and for the reader each. A small drawing can ask for any amount.
MOST_MEMORY = 4_000_000_000
# Points in a picture: what is read at all, and what is handed on. Qt takes 256 MB, 4 bytes each.
MOST_READ = 250_000_000
MOST_SHOWN = 60_000_000
# What FOLDER may hold, in bytes; the newest few stay in any case.
MOST_KEPT = 300_000_000
ALWAYS_KEPT = 2
# The names of the files in FOLDER, and how a PNG begins and ends.
KEPT = re.compile(r"[0-9a-f]{64}-\d+x\d+\.png")
BEGINS, ENDS = b"\x89PNG\r\n\x1a\n", b"\0\0\0\0IEND\xaeB`\x82"
# The side of the picture of an account, and the text in it that names one of MGEM's drawings.
FACE = 192
FACE_MARK = b"MGEM drawing\0"
DRAWINGS = ("image/svg+xml", "image/svg+xml-compressed")


def scale_for(size, box, cover):
    """Returns by how much a picture is to be made smaller or larger for its box."""
    ways = [box[0] / size[0], box[1] / size[1]]
    return min(max(ways) if cover else min(ways), (MOST_SHOWN / (size[0] * size[1])) ** 0.5)


def scaled(size, scale):
    return tuple(max(1, int(side * scale + 0.5)) for side in size)


def write_png(file, pixels, packing=0, text=b""):
    """Writes the pixels, and a text with its name before it. Without packing them, as large ones are, since that would
    take longer than all the rest."""
    def part(name, data):
        file.write(struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(data, zlib.crc32(name))))

    width, height, stride = pixels.get_width(), pixels.get_height(), pixels.get_rowstride()
    length = width * pixels.get_n_channels()
    data = memoryview(pixels.read_pixel_bytes().get_data())
    file.write(BEGINS)
    part(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6 if pixels.get_has_alpha() else 2, 0, 0, 0))
    if text:
        part(b"tEXt", text)
    packer = zlib.compressobj(packing)
    for top in range(0, height, 256):
        rows = b"".join(b"\0" + data[y * stride:y * stride + length] for y in range(top, min(top + 256, height)))
        part(b"IDAT", packer.compress(rows))
    part(b"IDAT", packer.flush())
    part(b"IEND", b"")


def read(loader, box, cover, most=MOST_READ):
    """Returns the pixels, and the size the picture has itself, of what a loader of glycin is for. One with more points
    than "most" is refused."""
    loader.set_sandbox_selector(Gly.SandboxSelector.BWRAP)
    loader.set_accepted_memory_formats(Gly.MemoryFormatSelection.R8G8B8 | Gly.MemoryFormatSelection.R8G8B8A8)
    image = loader.load()
    size = image.get_width(), image.get_height()
    if min(size) < 1 or size[0] * size[1] > most:
        sys.exit(4)
    if image.get_mime_type() in DRAWINGS:
        size = scaled(size, scale_for(size, box, cover))
        request = Gly.FrameRequest.new()
        request.set_scale(*size)
        frame = image.get_specific_frame(request)
    else:
        frame = image.next_frame()
    found = frame.get_width(), frame.get_height()
    if min(found) < 1 or found[0] * found[1] > most:
        sys.exit(4)
    alpha = frame.get_memory_format() == Gly.MemoryFormat.R8G8B8A8
    data, stride = frame.get_buf_bytes(), frame.get_stride()
    # What comes out of the sandbox is not trusted either.
    if stride < found[0] * (4 if alpha else 3) or stride * found[1] > data.get_size():
        sys.exit(1)
    pixels = GdkPixbuf.Pixbuf.new_from_bytes(data, GdkPixbuf.Colorspace.RGB, alpha, 8, *found, stride)
    scale = scale_for(found, box, cover)
    if scale < 1:
        pixels = pixels.scale_simple(*scaled(found, scale), GdkPixbuf.InterpType.BILINEAR)
    return pixels, size


def whole(path):
    """Returns whether a PNG is there to its end. One that was written as the computer went down can be empty."""
    # Not waiting for a pipe, as who shows it would.
    with open(os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NONBLOCK | os.O_NOFOLLOW), "rb") as file:
        if not stat.S_ISREG(os.fstat(file.fileno()).st_mode) or file.read(len(BEGINS)) != BEGINS:
            return False
        file.seek(-len(ENDS), os.SEEK_END)
        return file.read() == ENDS


class Folder:
    """A folder for the PNGs of pictures and nothing else, each by a name of 64 hexadecimal digits. Which there are is
    looked up once, when this is made. Others may use the folder too."""

    def __init__(self, path):
        os.makedirs(path, mode=0o700, exist_ok=True)
        self.path = path
        self.names = {name[:64]: name for name in os.listdir(path) if KEPT.fullmatch(name)}

    def find(self, key):
        """Returns the path of a PNG, or None when there is none or it is damaged."""
        if key in self.names:
            path = os.path.join(self.path, self.names[key])
            with contextlib.suppress(OSError):
                if whole(path):
                    os.utime(path)
                    return path
        return None

    def make(self, key, pixels, size, packing=0):
        """Writes the pixels of a picture, which has this size itself, and returns the path."""
        # Named after its writer, so that one that was killed is known by it.
        part = os.path.join(self.path, f"{os.getpid()}.part")
        try:
            with open(part, "xb") as file:
                write_png(file, pixels, packing)
            path = os.path.join(self.path, f"{key}-{size[0]}x{size[1]}.png")
            os.replace(part, path)
        except BaseException:
            os.unlink(part)
            raise
        return path

    def drop(self, place):
        """Takes away all PNGs of a file, by the half of their names that is its own."""
        for name in self.names.values():
            if name.startswith(place):
                with contextlib.suppress(FileNotFoundError):
                    os.unlink(os.path.join(self.path, name))

    def tidy(self):
        """Takes away the oldest files, and what a reader that was stopped has left."""
        found = []
        for name in os.listdir(self.path):
            path = os.path.join(self.path, name)
            writer = re.fullmatch(r"(\d+)\.part", name)
            with contextlib.suppress(FileNotFoundError):
                if writer and not os.path.exists(f"/proc/{writer[1]}"):
                    os.unlink(path)
                elif KEPT.fullmatch(name):
                    facts = os.lstat(path)
                    found.append((facts.st_mtime, facts.st_size, path))
        total = 0
        for place, (_, size, path) in enumerate(sorted(found, reverse=True)):
            total += size
            if place >= ALWAYS_KEPT and total > MOST_KEPT:
                with contextlib.suppress(FileNotFoundError):
                    os.unlink(path)


def half_key(text):
    """Returns half of the name of a PNG."""
    return hashlib.sha256(text.encode(errors="surrogateescape")).hexdigest()[:32]


def place_key(source):
    """Returns the half of the name that all PNGs of one file have, by whichever links it is reached."""
    path = source.get_path()
    return half_key(os.path.realpath(path) if path else source.get_uri())


def main(uri, folder, width, height, way):
    signal.alarm(PATIENCE)
    resource.setrlimit(resource.RLIMIT_AS, (MOST_MEMORY, MOST_MEMORY))
    source = Gio.File.new_for_uri(uri)
    facts = source.query_info("standard::type,standard::size,time::modified,time::modified-usec,unix::inode",
                              Gio.FileQueryInfoFlags.NONE)
    if facts.get_file_type() != Gio.FileType.REGULAR:
        sys.exit(1)
    asked = [width, height, way, *(facts.get_attribute_as_string(name) for name in
             ("standard::size", "time::modified", "time::modified-usec", "unix::inode"))]
    name = place_key(source) + half_key("\0".join(map(str, asked)))
    kept = Folder(folder)
    path = kept.find(name)
    if not path:
        path = kept.make(name, *read(Gly.Loader.new(source), (int(width), int(height)), way == "cover"))
        kept.tidy()
    print(path)


def face(uri, path, *how):
    """Makes the picture of an account, from a square of a picture or from the SVG of a drawing with this name."""
    signal.alarm(PATIENCE)
    resource.setrlimit(resource.RLIMIT_AS, (MOST_MEMORY, MOST_MEMORY))
    if uri == "-":
        loader, (x, y, side), text = Gly.Loader.new_for_bytes(GLib.Bytes.new(sys.stdin.buffer.read())), (0, 0, 1), \
            FACE_MARK + how[0].encode()
    else:
        loader, (x, y, side), text = Gly.Loader.new(Gio.File.new_for_uri(uri)), map(float, how), b""
    # Made as small as leaves the square with enough points, which takes the width alone.
    pixels, _ = read(loader, (FACE / side, 1), True)
    width, height = pixels.get_width(), pixels.get_height()
    side = max(1, min(round(side * width), width, height))
    x, y = (max(0, min(round(at * width), most - side)) for at, most in ((x, width), (y, height)))
    square = pixels.new_subpixbuf(x, y, side, side).scale_simple(FACE, FACE, GdkPixbuf.InterpType.BILINEAR)
    part = f"{path}.{os.getpid()}.part"
    try:
        with open(part, "xb") as file:
            write_png(file, square, 9, text)
        os.replace(part, path)
    except BaseException:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(part)
        raise


def forget(folder, path, *names):
    """Takes away the small pictures of the file at a path, MGEM's and those that other programs share.

    The names are paths that led to it, or did before it was replaced. One of another file is left out."""
    kept = Folder(folder)
    shared = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "thumbnails")
    for name in (path, *names):
        if os.path.exists(name) and not os.path.samefile(name, path):
            continue
        kept.drop(place_key(Gio.File.new_for_path(name)))
        # The others go by the URI, which can have links in it or not.
        for way in {name, os.path.realpath(name)}:
            uri = Gio.File.new_for_path(way).get_uri()
            small = hashlib.md5(uri.encode(), usedforsecurity=False).hexdigest() + ".png"
            for file in glob.glob(os.path.join(glob.escape(shared), "**", small), recursive=True):
                with contextlib.suppress(FileNotFoundError):
                    os.unlink(file)


if __name__ == "__main__":
    try:
        if sys.argv[1] == "--forget":
            forget(*sys.argv[2:])
        elif sys.argv[1] == "--face":
            face(*sys.argv[2:])
        else:
            main(*sys.argv[1:])
    except (GLib.GError, OSError) as error:
        print(error, file=sys.stderr)
        sys.exit(5 if getattr(error, "errno", None) in (errno.ENOSPC, errno.EDQUOT) else 1)
