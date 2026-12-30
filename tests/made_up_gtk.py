#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""An empty window of GTK 3 or 4, whichever is named, for programs_look.sh."""
import sys

import gi

gi.require_version("Gtk", sys.argv[1] + ".0")
from gi.repository import GLib, Gtk

window = Gtk.Window(title="GTK " + sys.argv[1])
window.set_default_size(300, 200)
window.present()
GLib.MainLoop().run()
