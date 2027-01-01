#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up program for layout_programs.sh and layout_stacks.sh.

made_up_program.py [--single] CLASS STEP...
    Its windows have this class. The steps are taken one after the other: "wait SECONDS", "window TITLE", "dialog TITLE"
    for a small window that floats, "close TITLE", "focus TITLE" to ask for the keyboard, "fill TITLE" to ask for the
    whole screen, "hide" to keep its environment from other processes, "wipe" to write over it, and "fail" to end with
    an error. With --single a second start has the first one take the steps, and ends.
    What is typed in its windows is added to /tmp/typed, a line for each letter: "TITLE LETTER".
"""
import ctypes
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gio, GLib

single = sys.argv[1] == "--single"
name, *steps = sys.argv[2 if single else 1:]
GLib.set_prgname(name)
from gi.repository import Gtk

windows = {}


def note(window, event):
    """Writes down a letter that was typed in a window."""
    letter = Gdk.keyval_to_unicode(event.keyval)
    if letter:
        with open("/tmp/typed", "a", encoding="utf-8") as file:
            print(window.get_title(), chr(letter), file=file)


def show(title, small):
    """Opens a window, which a fixed size makes float."""
    window = windows[title] = Gtk.Window(title=title)
    window.add(Gtk.Label(label=title))
    window.set_default_size(300, 200)
    if small:
        window.set_size_request(240, 120)
        window.set_resizable(False)
    program.hold()
    window.connect("key-press-event", note)
    window.connect("destroy", lambda _: program.release())
    window.show_all()


def wipe():
    """Writes over the environment that this was started with, as browsers do, with the end of a longer command line."""
    with open("/proc/self/stat", encoding="utf-8") as file:
        # Its first and last address are fields 50 and 51, and the third is the first one here.
        start, end = map(int, file.read().rpartition(")")[2].split()[47:49])
    ctypes.memset(start, 0, end - start)
    ctypes.memmove(start, b"eatures=One,Two", 15)


def take(rest):
    """Takes the steps that are left."""
    while rest:
        step, *rest = rest
        what, _, value = step.partition(" ")
        if what == "wait":
            program.hold()
            GLib.timeout_add(int(float(value) * 1000), lambda: (take(rest), program.release()) and False)
            return
        if what == "fail":
            sys.exit(1)
        if what == "hide":
            ctypes.CDLL(None).prctl(4, 0, 0, 0, 0)  # PR_SET_DUMPABLE, as password managers do
        elif what == "wipe":
            wipe()
        elif what == "close":
            windows.pop(value).destroy()
        elif what == "focus":
            windows[value].present()
        elif what == "fill":
            windows[value].fullscreen()
        else:
            show(value, what == "dialog")


program = Gtk.Application(application_id="org.example." + name,
                          flags=Gio.ApplicationFlags.FLAGS_NONE if single else Gio.ApplicationFlags.NON_UNIQUE)
program.connect("activate", lambda _: take(steps))
program.run([])
