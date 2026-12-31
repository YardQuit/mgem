#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Calls methods on the system's bus for Bus.qml. Each line of its input is a JSON object with
an "id", "service", "path", "interface", "method", the "signature" of the arguments and
"arguments", a list, and the "limit" in seconds. For each it prints a line with the id and the "result", a list, or an
"error" with its "name" and "message". polkit may ask the person for a password; it remembers
that for this process for some minutes, so one of these serves a window as long as it is open."""
import json

from gi.repository import Gio, GLib

loop = GLib.MainLoop()


def say(answer):
    print(json.dumps(answer, default=str), flush=True)


def call(asked):
    def done(source, result):
        try:
            answer = source.call_finish(result)
            say({"id": asked["id"], "result": list(answer.unpack())})
        except GLib.Error as error:
            late = error.matches(Gio.io_error_quark(), Gio.IOErrorEnum.TIMED_OUT)
            name = Gio.DBusError.get_remote_error(error) or ("org.freedesktop.DBus.Error.NoReply" if late else "")
            # Without the name of the error, which GLib puts first. Gio's own strip_remote_error leaves it here.
            message = error.message.removeprefix(f"GDBus.Error:{name}: ")
            say({"id": asked["id"], "error": {"name": name, "message": message}})

    bus.call(asked["service"], asked["path"], asked["interface"], asked["method"],
             GLib.Variant(f"({asked['signature']})", tuple(asked["arguments"])), None,
             Gio.DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, asked["limit"] * 1000, None, done)


def heard(line):
    asked = json.loads(line)
    try:
        call(asked)
    except (GLib.Error, KeyError, TypeError, ValueError) as error:
        say({"id": asked.get("id"), "error": {"name": type(error).__name__, "message": "The request was not understood"}})


rest = b""


def readable(source, _condition):
    """Several lines can come at once, and one in parts."""
    global rest
    data = source.read(65536)
    if not data:
        loop.quit()
        return False
    *lines, rest = (rest + data).split(b"\n")
    for line in lines:
        heard(line)
    return True


bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
GLib.io_add_watch(open(0, "rb", buffering=0), GLib.PRIORITY_DEFAULT, GLib.IOCondition.IN | GLib.IOCondition.HUP, readable)
loop.run()
