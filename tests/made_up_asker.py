#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Asks the desktop portal for a picture of the screen, for a colour from it, for the camera or to run in the background,
as another program does.

    made_up_asker.py Screenshot|PickColor|AccessCamera|RequestBackground [NAME=VALUE...]
    made_up_asker.py AccessDialog FILE

The second has mgem-access-portal ask the question in FILE, which has the arguments after the first two and the choices as
JSON, and "app" for the ID. It says for that that it is the portal, which may not run then.

Each NAME is an option of the call, with true, false, a number or a text, or one of these:
    app=ID          it says that this is its ID, for which there has to be a .desktop file
    close=SECONDS   it takes the request back after that time
    leave=SECONDS   it ends after that time, without a word
    direct=NAME     it does not ask the portal, but what has this name on the bus, and says permission_store_checked

It prints the number of the answer and the address or the colour, or the error.
"""
import json
import sys
import time

from gi.repository import Gio, GLib

PATH = "/org/freedesktop/portal/desktop"
PORTAL = "org.freedesktop.portal."

method = sys.argv[1]
# Where the portal has each, when that is not with the pictures, and what its arguments are.
PLACES = {"AccessCamera": ("Camera", "(a{sv})"), "RequestBackground": ("Background", "(sa{sv})")}
given = {} if method == "AccessDialog" else dict(one.split("=", 1) for one in sys.argv[2:])
app, close, leave, direct = (given.pop(name, None) for name in ("app", "close", "leave", "direct"))
options = {name: GLib.Variant("b", value == "true") if value in ("true", "false")
           else GLib.Variant("u", int(value)) if value.isdigit() else GLib.Variant("s", value)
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


def question(path):
    """Asks the question in a file, and prints the answer."""
    with open(path, encoding="utf-8") as file:
        asked = json.load(file)
    call("org.freedesktop.DBus", "/", "org.freedesktop.DBus", "RequestName", GLib.Variant("(su)", (PORTAL + "Desktop", 4)))
    # mgem-access-portal hears of that by the bus, too.
    part = "org.freedesktop.impl.portal.desktop.mgem.access"
    call("org.freedesktop.DBus", "/", "org.freedesktop.DBus", "StartServiceByName", GLib.Variant("(su)", (part, 0)))
    time.sleep(0.3)
    more = {name: GLib.Variant("b" if name == "modal" else "s", value) for name, value in asked.get("options", {}).items()}
    if "choices" in asked:
        more["choices"] = GLib.Variant("a(ssa(ss)s)", asked["choices"])
    print(*call(part, PATH, "org.freedesktop.impl.portal.Access", "AccessDialog",
                GLib.Variant("(osssssa{sv})", (PATH + "/request/1", asked.get("app", ""), asked.get("window", ""),
                                               asked.get("title", ""), asked.get("subtitle", ""), asked.get("body", ""), more)),
                "(ua{sv})").unpack(), flush=True)


try:
    if method == "AccessDialog":
        question(sys.argv[2])
        sys.exit()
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
    place, kind = PLACES.get(method, ("Screenshot", "(sa{sv})"))
    call(PORTAL + "Desktop", PATH, PORTAL + place, method, GLib.Variant(kind, ("", options) if kind[1] == "s" else (options,)))
    after(close, take_back)
    after(leave, loop.quit)
    loop.run()
except GLib.Error as problem:
    print(Gio.DBusError.get_remote_error(problem) or problem.message)
