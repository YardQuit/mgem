#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Windows and pictures for frame.sh.

frame.py window KIND TITLE [WIDTH HEIGHT]
    Opens a window: "gtk3" or "gtk4" with nothing said about its frame, "header3" or "header4" with
    GTK's own header bar, "adwaita", or "qt". WIDTH and HEIGHT are 400 and 200 if they are left out.
    A dialog of a window is "dialog", and "menu X Y" a menu of X11 at a place of the screen. Any of the GTK 3 ones is an X11 program with GDK_BACKEND=x11.
frame.py same PICTURE WIDTH HEIGHT X Y OTHER_X OTHER_Y
    Compares two parts of a picture and prints how many of their pixels differ clearly.
frame.py room PICTURE X Y DESK
    Prints how many pixels are between Y and the line of the frame, upwards, with the desk of
    this colour above it.
frame.py colour PICTURE X Y
    Prints the colour of a pixel, as six hexadecimal digits.
"""
import sys

import gi


def gtk(kind, title, width, height):
    """Shows a GTK window until it is closed."""
    version = "4.0" if kind in ("gtk4", "header4", "adwaita") else "3.0"
    gi.require_version("Gtk", version)
    from gi.repository import GLib, Gtk
    loop = GLib.MainLoop()
    if kind == "adwaita":
        gi.require_version("Adw", "1")
        from gi.repository import Adw
        Adw.init()
        window = Adw.Window(title=title, content=Adw.HeaderBar())
    else:
        if version == "4.0":
            Gtk.init()
        window = Gtk.Window(title=title)
        if kind.startswith("header"):
            window.set_titlebar(Gtk.HeaderBar() if version == "4.0" else Gtk.HeaderBar(title=title, show_close_button=True))
    window.set_default_size(width, height)
    if version == "4.0":
        window.connect("close-request", lambda *_: loop.quit())
        window.present()
    else:
        window.connect("destroy", lambda *_: loop.quit())
        window.show_all()
    if kind == "dialog":
        ask = Gtk.Dialog(title="Ask", transient_for=window)
        ask.set_default_size(200, 100)
        GLib.timeout_add(300, lambda: ask.show_all())
    loop.run()


def menu(x, y):
    """Shows a menu of X11, 120 x 90 in size, that no program manages."""
    gi.require_version("Gdk", "3.0")
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gdk, Gtk
    window = Gtk.Window(type=Gtk.WindowType.POPUP, title="Menu", accept_focus=False)
    window.set_type_hint(Gdk.WindowTypeHint.POPUP_MENU)
    window.set_default_size(120, 90)
    window.move(x, y)
    window.show_all()
    Gtk.main()


def qt(title, width, height):
    """Shows a Qt window until it is closed."""
    from PyQt6.QtWidgets import QApplication, QWidget
    program = QApplication(sys.argv[:1])
    window = QWidget()
    window.setWindowTitle(title)
    window.resize(width, height)
    window.show()
    program.exec()


def picture(path):
    """Returns a function that gives the red, green and blue of a pixel."""
    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf
    image = GdkPixbuf.Pixbuf.new_from_file(path)
    data, row, step = image.get_pixels(), image.get_rowstride(), image.get_n_channels()
    return lambda x, y: tuple(data[y * row + x * step:][:3])


def main():
    command, *rest = sys.argv[1:]
    if command == "window":
        kind, title, *size = rest
        if kind == "menu":
            menu(int(title), int(size[0]))
            return
        width, height = map(int, size or (400, 200))
        if kind == "qt":
            qt(title, width, height)
        else:
            gtk(kind, title, width, height)
    elif command == "same":
        at = picture(rest[0])
        width, height, x, y, other_x, other_y = map(int, rest[1:])
        print(sum(max(abs(a - b) for a, b in zip(at(x + i, y + j), at(other_x + i, other_y + j))) > 96
                  for j in range(height) for i in range(width)))
    elif command == "room":
        at, x, y = picture(rest[0]), int(rest[1]), int(rest[2])
        above = next(top for top in range(y) if "%02x%02x%02x" % at(x, y - top - 1) == rest[3])
        print(max(0, above - 1))
    elif command == "colour":
        print("%02x%02x%02x" % picture(rest[0])(*map(int, rest[1:])))


main()
