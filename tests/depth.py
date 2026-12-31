#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Windows of one colour and pictures for depth.sh.

depth.py window TITLE COLOUR [WIDTH HEIGHT] [KIND]
    Opens a window. COLOUR is six hexadecimal digits, or eight for one that lets through what is under it.
    With KIND "modal" or "palette" it has another at once, named after it with "-ask" or "-tool", which waits for an
    answer or does not. The signal USR1 hides that one, USR2 shows it, HUP closes it, and WINCH has it wait or no
    longer.
    A click on the window is written to /tmp/TITLE-clicks. With GDK_BACKEND=x11 all this is of X11.
depth.py colours PICTURE X,Y...
    Prints the colours of these pixels, as six hexadecimal digits.
depth.py lightest PICTURE X Y WIDTH HEIGHT
    Prints the colour of the lightest pixel in this part, such as of the letters in a dark title.
depth.py seams PICTURE X Y WIDTH HEIGHT SCALE
    Prints on how many of its four sides a dark window without a frame has a light pixel between its edge and the gap
    around it. The place is in units of length.
depth.py differ PICTURE OTHER X Y WIDTH HEIGHT
    Prints how many pixels differ in this part of two pictures.
"""
import signal
import sys

import gi


def painted(title, colour, width, height):
    from gi.repository import Gdk, Gtk
    window = Gtk.Window(title=title, default_width=width, default_height=height)
    style = Gtk.CssProvider()
    name = "c" + colour
    style.load_from_string(f"window.{name} {{ background: #{colour}; box-shadow: none; border-radius: 0; }}")
    Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), style, 900)
    window.add_css_class(name)
    return window


def show(title, colour, width=300, height=200, kind=""):
    gi.require_version("Gtk", "4.0")
    from gi.repository import GLib, Gtk
    GLib.set_prgname("depth.py")
    Gtk.init()
    loop = GLib.MainLoop()
    window = painted(title, colour, int(width), int(height))
    window.connect("close-request", lambda *_: loop.quit())

    def clicked(*_):
        with open(f"/tmp/{title}-clicks", "a", encoding="utf-8") as file:
            file.write("click\n")

    press = Gtk.GestureClick()
    press.connect("pressed", clicked)
    window.add_controller(press)
    window.present()
    if kind:
        other = painted(title + ("-ask" if kind == "modal" else "-tool"), "4040ff", 160, 100)
        other.set_transient_for(window)
        other.set_modal(kind == "modal")
        GLib.timeout_add(300, other.present)
        for number, act in ((signal.SIGUSR1, lambda: other.set_visible(False)), (signal.SIGUSR2, other.present),
                            (signal.SIGHUP, other.destroy),
                            (signal.SIGWINCH, lambda: other.set_modal(not other.get_modal()))):
            GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, number, lambda act=act: act() or True)
    loop.run()


def picture(path):
    """Returns a function that gives the red, green and blue of a pixel."""
    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf
    image = GdkPixbuf.Pixbuf.new_from_file(path)
    data, row, step = image.get_pixels(), image.get_rowstride(), image.get_n_channels()

    def at(x, y):
        start = y * row + x * step
        return tuple(data[start:start + 3])
    return at


def seams(at, left, top, width, height, scale):
    """Returns on how many sides something light lies between a dark window and the gap around it."""
    def seam(x, y, across, down):
        light = [sum(at(x + across * step, y + down * step)) > 384 for step in range(16)]
        # Dark from the window to the end of the gap, and light from there on.
        return light != sorted(light)

    x, y = round((left + width / 2) * scale), round((top + height / 2) * scale)
    right, bottom = round((left + width) * scale), round((top + height) * scale)
    return sum((seam(round(left * scale) + 2, y, -1, 0), seam(right - 3, y, 1, 0),
                seam(x, round(top * scale) + 2, 0, -1), seam(x, bottom - 3, 0, 1)))


def main():
    command, *rest = sys.argv[1:]
    if command == "window":
        show(*rest)
    elif command == "colours":
        at = picture(rest[0])
        print(" ".join("%02x%02x%02x" % at(*map(int, place.split(","))) for place in rest[1:]))
    elif command == "lightest":
        at = picture(rest[0])
        left, top, width, height = map(int, rest[1:])
        pixels = (at(x, y) for y in range(top, top + height) for x in range(left, left + width))
        print("%02x%02x%02x" % max(pixels, key=sum))
    elif command == "seams":
        print(seams(picture(rest[0]), *map(float, rest[1:])))
    elif command == "differ":
        one, other = picture(rest[0]), picture(rest[1])
        left, top, width, height = map(int, rest[2:])
        print(sum(one(x, y) != other(x, y) for y in range(top, top + height) for x in range(left, left + width)))


main()
