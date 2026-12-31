#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads a moving GIF as a program that shows it does, for the tests of recordings.

    gif_frames.py FILE facts           its size, how many pictures it has and how long it is in hundredths of a second
    gif_frames.py FILE at X Y          the colour of a pixel in each picture, "rrggbb", those that follow each other once
    gif_frames.py FILE has RRGGBB      in how many pictures a colour is
    gif_frames.py FILE save N PNG      writes picture N, of which the first is 0 and the last -1

It stops with an error at anything that is not as it has to be."""
import struct
import sys


def unpacked(data, least, count):
    """Returns the pixels of one picture, by the packing of GIF."""
    clear, end = 1 << least, (1 << least) + 1
    words, width = [bytes([one]) for one in range(clear)] + [b"", b""], least + 1
    out, last, bits, held = bytearray(), None, 0, 0
    for byte in data:
        held |= byte << bits
        bits += 8
        while bits >= width:
            code, held, bits = held & (1 << width) - 1, held >> width, bits - width
            if code == clear:
                words, width, last = words[:end + 1], least + 1, None
                continue
            if code == end:
                assert len(out) == count, f"{len(out)} pixels and not {count}"
                return bytes(out)
            word = words[code] if code < len(words) else last + last[:1]
            out += word
            if last is not None and len(words) < 4096:
                words.append(last + word[:1])
                if len(words) == 1 << width and width < 12:
                    width += 1
            last = word
    raise ValueError("a picture without an end")


def pictures(path):
    """Yields each picture as it is seen, as a list of colours, with how long it stays."""
    with open(path, "rb") as file:
        data = file.read()
    assert data[:6] == b"GIF89a" and data[-1] == 0x3b, "it is not whole"
    width, height, flags = struct.unpack_from("<HHB", data, 6)
    assert not flags & 0x80
    at, screen, stays, through = 13, [None] * (width * height), 0, None

    def blocks(at):
        found = bytearray()
        while data[at]:
            found += data[at + 1:at + 1 + data[at]]
            at += data[at] + 1
        return bytes(found), at + 1

    yield width, height
    while data[at] != 0x3b:
        if data[at] == 0x21:
            block, after = blocks(at + 2)
            if data[at + 1] == 0xf9:
                through = block[3] if block[0] & 1 else None
                stays = struct.unpack_from("<H", block, 1)[0]
            at = after
            continue
        assert data[at] == 0x2c, "an unknown block"
        left, top, wide, high, flags = struct.unpack_from("<HHHHB", data, at + 1)
        at += 10
        size = 2 << (flags & 7)
        colours = [data[at + 3 * one:at + 3 * one + 3].hex() for one in range(size)]
        at += 3 * size
        packed, after = blocks(at + 1)
        points = unpacked(packed, data[at], wide * high)
        at = after
        for y in range(high):
            row = points[y * wide:(y + 1) * wide]
            start = (top + y) * width + left
            screen[start:start + wide] = [screen[start + x] if one == through else colours[one]
                                          for x, one in enumerate(row)]
        assert None not in screen, "a hole"
        yield screen, stays
    assert at == len(data) - 1


def save(screen, width, height, path):
    import cairo
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, width, height)
    data, stride = surface.get_data(), surface.get_stride()
    for y in range(height):
        data[y * stride:y * stride + 4 * width] = b"".join(bytes.fromhex(one)[::-1] + b"\xff"
                                                           for one in screen[y * width:(y + 1) * width])
    surface.mark_dirty()
    surface.write_to_png(path)


def main(path, what, *given):
    found = pictures(path)
    width, height = next(found)
    if what == "facts":
        times = [stays for _, stays in found]
        print(f"{width}x{height} {len(times)} {sum(times)}")
    elif what == "at":
        seen, place = [], int(given[1]) * width + int(given[0])
        for screen, _ in found:
            if not seen or seen[-1] != screen[place]:
                seen.append(screen[place])
        print(*seen)
    elif what == "has":
        print(sum(given[0] in screen for screen, _ in found))
    elif what == "save":
        # The list is changed by the next picture.
        kept = [screen[:] for screen, _ in found]
        save(kept[int(given[0])], width, height, given[1])


main(*sys.argv[1:])
