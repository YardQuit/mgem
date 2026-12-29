#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Windows and pictures for frame.sh.

frame.py window KIND TITLE [WIDTH HEIGHT]
    Opens a window: "gtk3" or "gtk4" with nothing said about its frame, "header3" or "header4" with
    GTK's own header bar, "adwaita", or "qt". "toolbar" is made as Gliff is: its header bar has no title and
    no buttons, and is gone on the full screen. APP_ID in the environment is the program's name.
    WIDTH and HEIGHT are 400 and 200 if they are left out.
    A dialog of a window is "dialog", and "menu X Y" a menu of X11 at a place of the screen. Any of the GTK 3 ones is an X11 program with GDK_BACKEND=x11.
frame.py same PICTURE WIDTH HEIGHT X Y OTHER_X OTHER_Y
    Compares two parts of a picture and prints how many of their pixels differ clearly.
frame.py title PICTURE OTHER SCALE
    Compares the titles of the two windows that frame.sh has at 60, 100 and 60, 260, the first in one
    picture and the second in the other, and prints how many pixels differ beside the name.
frame.py room PICTURE X Y DESK
    Prints how many pixels are between Y and the line of the frame, upwards, with the desk of
    this colour above it.
frame.py colour PICTURE X Y
    Prints the colour of a pixel, as six hexadecimal digits.
"""
import os
import sys

import gi


def gtk(kind, title, width, height):
    """Shows a GTK window until it is closed."""
    version = "4.0" if kind in ("gtk4", "header4", "adwaita", "toolbar") else "3.0"
    gi.require_version("Gtk", version)
    from gi.repository import GLib
    # GTK 3 reads the name as it is imported.
    GLib.set_prgname(os.environ.get("APP_ID", "frame.py"))
    from gi.repository import Gtk
    loop = GLib.MainLoop()
    if kind in ("adwaita", "toolbar"):
        gi.require_version("Adw", "1")
        from gi.repository import Adw
        Adw.init()
        window = Adw.Window(title=title)
        window.set_content(Adw.HeaderBar() if kind == "adwaita" else toolbar(window))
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


def toolbar(window):
    """Returns contents with a header bar like Gliff's over a dark picture."""
    from gi.repository import Adw, Gtk
    header = Adw.HeaderBar(show_title=False, decoration_layout="")
    header.pack_start(Gtk.Entry(placeholder_text="user@host"))
    full = Gtk.Button(icon_name="view-fullscreen-symbolic")
    full.connect("clicked", lambda *_: window.fullscreen())
    header.pack_end(full)
    colour = Gtk.CssProvider()
    colour.load_from_string(".video { background: #203040; }")
    Gtk.StyleContext.add_provider_for_display(window.get_display(), colour, 800)
    content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    content.append(header)
    content.append(Gtk.Box(vexpand=True, css_classes=["video"]))
    window.connect("notify::fullscreened", lambda *_: header.set_visible(not window.is_fullscreen()))
    return content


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
    elif command == "title":
        one, other, scale = picture(rest[0]), picture(rest[1]), float(rest[2])
        left, top, line = round(60 * scale), round(100 * scale), max(1, int(scale))
        width, height = round(502 * scale) - 2 * line, round(28 * scale)
        # The name has 4 letters and 12 units of room at both sides.
        name, box = range(width // 2 - round(33 * scale), width // 2 + round(33 * scale)), round(28 * scale)
        # Where the scale is a fraction, Hyprland can round the place and the width of a window to a pixel more or less.
        spare = 0 if scale == int(scale) else 1
        beside = [x for x in range(box, width - box - 2 * spare) if x not in name]

        def rows(at, corner_x, corner_y):
            return [at(corner_x + x, corner_y + y) for y in range(height) for x in beside]

        own = rows(one, left + line, top + line)
        best = len(own)
        for dx, dy in ((dx, dy) for dx in (0, -spare, spare) for dy in (0, -spare, spare)):
            found = rows(other, round(61 * scale) + dx, round(261 * scale) + dy)
            best = min(best, sum(a != b and max(abs(i - j) for i, j in zip(a, b)) > 40 for a, b in zip(own, found)))
            if best == 0:
                break
        print(best)
    elif command == "room":
        at, x, y = picture(rest[0]), int(rest[1]), int(rest[2])
        above = next(top for top in range(y) if "%02x%02x%02x" % at(x, y - top - 1) == rest[3])
        print(max(0, above - 1))
    elif command == "colour":
        print("%02x%02x%02x" % picture(rest[0])(*map(int, rest[1:])))


main()
