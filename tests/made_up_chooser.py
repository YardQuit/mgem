#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Asks the desktop portal for files or for a place to save one, as another program does.

    made_up_chooser.py OpenFile|SaveFile|SaveFiles [NAME=VALUE...]

Each NAME is an option of the call, with its value as JSON or as it stands, or one of these:
    app=ID          it says that this is its ID, for which there has to be a .desktop file
    title=TEXT      the title
    close=SECONDS   it takes the request back after that time
    leave=SECONDS   it ends after that time, without a word
    direct=NAME     it does not ask the portal, but what has this name on the bus

A filter is [NAME, [[0, PATTERN] or [1, TYPE], ...]] and a choice [ID, LABEL, [[ID, LABEL], ...], ID]. Folders and names
of files are sent as bytes. It prints the number of the answer and what came with it as JSON, or the error.
"""
import json
import sys

from gi.repository import Gio, GLib

PATH = "/org/freedesktop/portal/desktop"
PORTAL = "org.freedesktop.portal."
KINDS = {"filters": "a(sa(us))", "current_filter": "(sa(us))", "choices": "a(ssa(ss)s)", "multiple": "b",
         "directory": "b", "modal": "b", "accept_label": "s", "current_name": "s"}


def variant(name, value):
    if name == "files":
        return GLib.Variant.new_bytestring_array(value)
    if name in ("current_folder", "current_file"):
        return GLib.Variant.new_bytestring(value.encode("utf-8", "surrogateescape"))
    return GLib.Variant(KINDS[name], value)


def read(text):
    try:
        return json.loads(text)
    except ValueError:
        return text


def tuples(value):
    """Lists as tuples, all the way in, which both arrays and structs are made of."""
    return tuple(tuples(one) for one in value) if isinstance(value, list) else value


method = sys.argv[1]
given = dict(one.split("=", 1) for one in sys.argv[2:])
app, title, close, leave, direct = (given.pop(name, None) for name in ("app", "title", "close", "leave", "direct"))
options = {}
for name, text in given.items():
    value = read(text) if KINDS.get(name) != "s" else text
    options[name] = variant(name, value if name == "files" else tuples(value))
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
loop = GLib.MainLoop()


def call(name, path, interface, member, arguments, kind=None):
    return bus.call_sync(name, path, interface, member, arguments, kind and GLib.VariantType(kind),
                         Gio.DBusCallFlags.NONE, 60000, None)


def told(number, results):
    print(number, json.dumps(results, sort_keys=True), flush=True)
    loop.quit()


def after(seconds, action):
    if seconds is not None:
        GLib.timeout_add(int(float(seconds) * 1000), action)


def take_back():
    call(PORTAL + "Desktop", request, PORTAL + "Request", "Close", None)
    print("closed", flush=True)
    # No answer may come after that.
    GLib.timeout_add(1500, loop.quit)


try:
    if direct:
        told(*call(direct, PATH, "org.freedesktop.impl.portal.FileChooser", method,
                   GLib.Variant("(osssa{sv})", (PATH + "/request/1", app or "", "", title or "", options)), "(ua{sv})").unpack())
        sys.exit()
    if app:
        call(PORTAL + "Desktop", PATH, "org.freedesktop.host.portal.Registry", "Register",
             GLib.Variant("(sa{sv})", (app, {})))
    request = f"{PATH}/request/{bus.get_unique_name()[1:].replace('.', '_')}/asked"
    bus.signal_subscribe(PORTAL + "Desktop", PORTAL + "Request", "Response", request, None, Gio.DBusSignalFlags.NONE,
                         lambda *signal: told(*signal[5].unpack()))
    options["handle_token"] = GLib.Variant("s", "asked")
    call(PORTAL + "Desktop", PATH, PORTAL + "FileChooser", method, GLib.Variant("(ssa{sv})", ("", title or "", options)))
    after(close, take_back)
    after(leave, loop.quit)
    loop.run()
except GLib.Error as problem:
    print(Gio.DBusError.get_remote_error(problem) or problem.message)
