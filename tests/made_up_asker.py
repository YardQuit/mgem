#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Asks the desktop portal for a picture of the screen or for a colour from it, as another program does.

    made_up_asker.py Screenshot|PickColor [NAME=VALUE...]

Each NAME is an option of the call, with true, false or a number, or one of these:
    app=ID          it says that this is its ID, for which there has to be a .desktop file
    close=SECONDS   it takes the request back after that time
    leave=SECONDS   it ends after that time, without a word
    direct=NAME     it does not ask the portal, but what has this name on the bus, and says permission_store_checked

It prints the number of the answer and the address or the colour, or the error.
"""
import sys

from gi.repository import Gio, GLib

PATH = "/org/freedesktop/portal/desktop"
PORTAL = "org.freedesktop.portal."

method = sys.argv[1]
given = dict(one.split("=", 1) for one in sys.argv[2:])
app, close, leave, direct = (given.pop(name, None) for name in ("app", "close", "leave", "direct"))
options = {name: GLib.Variant("b", value == "true") if value in ("true", "false") else GLib.Variant("u", int(value))
           for name, value in given.items()}
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
loop = GLib.MainLoop()


def call(name, path, interface, member, arguments, kind=None):
    return bus.call_sync(name, path, interface, member, arguments, kind and GLib.VariantType(kind),
                         Gio.DBusCallFlags.NONE, 60000, None)


def told(number, results):
    print(number, *(value if name == "uri" else " ".join(f"{part:.4f}" for part in value)
                    for name, value in results.items()), flush=True)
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
        options["permission_store_checked"] = GLib.Variant("b", True)
        told(*call(direct, PATH, "org.freedesktop.impl.portal.Screenshot", method,
                   GLib.Variant("(ossa{sv})", (PATH + "/request/1", app or "", "", options)), "(ua{sv})").unpack())
        sys.exit()
    if app:
        call(PORTAL + "Desktop", PATH, "org.freedesktop.host.portal.Registry", "Register",
             GLib.Variant("(sa{sv})", (app, {})))
    token = "asked"
    request = f"{PATH}/request/{bus.get_unique_name()[1:].replace('.', '_')}/{token}"
    bus.signal_subscribe(PORTAL + "Desktop", PORTAL + "Request", "Response", request, None, Gio.DBusSignalFlags.NONE,
                         lambda *signal: told(*signal[5].unpack()))
    options["handle_token"] = GLib.Variant("s", token)
    call(PORTAL + "Desktop", PATH, PORTAL + "Screenshot", method, GLib.Variant("(sa{sv})", ("", options)))
    after(close, take_back)
    after(leave, loop.quit)
    loop.run()
except GLib.Error as problem:
    print(Gio.DBusError.get_remote_error(problem) or problem.message)
