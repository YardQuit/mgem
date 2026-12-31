#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Calls methods on the system's bus for Bus.qml. Each line of its input is a JSON object with
an "id", "service", "path", "interface", "method", the "signature" of the arguments and
"arguments", a list. For each it prints a line with the id and the "result", a list, or an
"error" with its "name" and "message". polkit may ask the person for a password; it remembers
that for this process for some minutes, so one of these serves a window as long as it is open.

An argument {"crypt": text} stands for the text in the form in which passwords are stored. So
no password is in the arguments of a program or in an answer."""
import ctypes
import json

from gi.repository import Gio, GLib

loop = GLib.MainLoop()


def crypted(text):
    if "\0" in text:
        raise ValueError("The password cannot be stored")
    library = ctypes.CDLL("libcrypt.so.2")
    library.crypt_gensalt.restype = library.crypt.restype = ctypes.c_char_p
    library.crypt_gensalt.argtypes = [ctypes.c_char_p, ctypes.c_ulong, ctypes.c_char_p, ctypes.c_int]
    library.crypt.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
    # The library's own choice of method, as passwd has it.
    salt = library.crypt_gensalt(None, 0, None, 0)
    stored = library.crypt(text.encode(), salt) if salt else None
    if not stored or stored.startswith(b"*"):
        raise ValueError("The password cannot be stored")
    return stored.decode()


def say(answer):
    print(json.dumps(answer, default=str), flush=True)


def call(asked):
    def done(source, result):
        try:
            answer = source.call_finish(result)
            say({"id": asked["id"], "result": list(answer.unpack())})
        except GLib.Error as error:
            name = Gio.DBusError.get_remote_error(error) or ""
            # Without the name of the error, which GLib puts first. Gio's own strip_remote_error leaves it here.
            message = error.message.removeprefix(f"GDBus.Error:{name}: ")
            say({"id": asked["id"], "error": {"name": name, "message": message}})

    arguments = [crypted(one["crypt"]) if isinstance(one, dict) and "crypt" in one else one for one in asked["arguments"]]
    # Five minutes, for a person may be looking for the password.
    bus.call(asked["service"], asked["path"], asked["interface"], asked["method"],
             GLib.Variant(f"({asked['signature']})", tuple(arguments)), None,
             Gio.DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 300000, None, done)


def heard(line):
    asked = json.loads(line)
    try:
        call(asked)
    except (GLib.Error, KeyError, TypeError, ValueError) as error:
        # Without the arguments, which could have a password in them.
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
