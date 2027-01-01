#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A window over most of the screen that goes away at a click, for the tests of questions that lie under it.

    made_up_cover.py large    a large one that closes at the second click in it
    made_up_cover.py full     one that fills the screen and closes
    made_up_cover.py leaves   one that leaves the full screen at the second click and stays, large
    made_up_cover.py shrinks  one that is small then
    made_up_cover.py nears X Y   one that fills the screen and closes as the pointer comes near this place

It prints a line for each click, and one when it closes for the pointer.
"""
import math
import sys

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import GLib, Gtk

app = Gtk.Application(application_id="org.mgem.MadeUp.Cover")
clicks = []


def opened(app):
    window = Gtk.ApplicationWindow(application=app, title="cover", decorated=False)
    width, height = (200, 100) if sys.argv[1] == "shrinks" else (1100, 600)
    window.set_child(Gtk.Label(label="Go on with a click", width_request=width, height_request=height))
    clicked = Gtk.GestureClick()

    def released(*_):
        clicks.append(True)
        print("click", len(clicks), flush=True)
        if len(clicks) == 2:
            (window.unfullscreen if sys.argv[1] in ("leaves", "shrinks") else window.close)()

    def moved(_, x, y):
        if app.get_windows() and window.is_fullscreen() and math.hypot(x - int(sys.argv[2]), y - int(sys.argv[3])) < 200:
            print("near", flush=True)
            window.close()

    if sys.argv[1] == "nears":
        pointer = Gtk.EventControllerMotion()
        pointer.connect("motion", moved)
        window.add_controller(pointer)
    clicked.connect("released", released)
    window.add_controller(clicked)
    window.present()
    # It has its own size first, to come back to.
    if sys.argv[1] != "large":
        GLib.timeout_add(500, window.fullscreen)


app.connect("activate", opened)
app.run(None)
