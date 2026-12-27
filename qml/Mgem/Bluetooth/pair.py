#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Pairs with one Bluetooth device: pair.py OBJECT, its path on the bus. It prints what BlueZ
asks, a JSON object with an "id", a "kind" and a "code" on each line. An answer is a line with
the id, a space and the text; one for an earlier question does not count. It ends with 0 when
the device is paired, and gives up when its input is closed. BlueZ asks it also about what
other devices begin when nobody else is there to ask, and all of that is refused."""
import json
import sys

from gi.repository import Gio, GLib

AGENT = "/org/mgem/pairing"
INTERFACE = """<node><interface name="org.bluez.Agent1">
<method name="Release"/><method name="Cancel"/>
<method name="RequestPinCode"><arg type="o" direction="in"/><arg type="s" direction="out"/></method>
<method name="DisplayPinCode"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
<method name="RequestPasskey"><arg type="o" direction="in"/><arg type="u" direction="out"/></method>
<method name="DisplayPasskey"><arg type="o" direction="in"/><arg type="u" direction="in"/><arg type="q" direction="in"/></method>
<method name="RequestConfirmation"><arg type="o" direction="in"/><arg type="u" direction="in"/></method>
<method name="RequestAuthorization"><arg type="o" direction="in"/></method>
<method name="AuthorizeService"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
</interface></node>"""

device = sys.argv[1]
loop = GLib.MainLoop()
waiting = None
number = 0
rest = b""
code = 1


def say(kind, text=""):
    global number
    number += 1
    print(json.dumps({"id": number, "kind": kind, "code": text}), flush=True)


def refuse(invocation):
    invocation.return_dbus_error("org.bluez.Error.Rejected", "Refused")


def asked(_bus, _sender, _path, _interface, method, given, invocation):
    global waiting
    given = given.unpack()
    if method in ("Release", "Cancel"):
        waiting = None
        say("none")
        invocation.return_value(None)
    elif given[0] != device or method in ("RequestAuthorization", "AuthorizeService"):
        # These two come only when the other side begins.
        refuse(invocation)
    elif method in ("DisplayPinCode", "DisplayPasskey"):
        say("show", given[1] if method == "DisplayPinCode" else f"{given[1]:06}")
        invocation.return_value(None)
    else:
        kind = {"RequestPinCode": "pin", "RequestPasskey": "passkey", "RequestConfirmation": "confirm"}[method]
        waiting = (kind, invocation)
        say(kind, f"{given[1]:06}" if kind == "confirm" else "")


def answered(source, _condition):
    global rest
    data = source.read(4096)
    if not data:
        loop.quit()
        return False
    *lines, rest = (rest + data).split(b"\n")
    for line in lines:
        answer(*line.decode().partition(" ")[::2])
    return True


def answer(asked_as, text):
    global waiting
    if not waiting or asked_as != str(number):
        return
    kind, invocation = waiting
    waiting = None
    if kind == "confirm" and text == "yes":
        invocation.return_value(None)
    elif kind == "pin":
        invocation.return_value(GLib.Variant("(s)", (text,)))
    elif kind == "passkey" and text.isdecimal():
        invocation.return_value(GLib.Variant("(u)", (int(text),)))
    else:
        refuse(invocation)


def paired(source, result):
    global code
    try:
        source.call_finish(result)
        code = 0
    except GLib.Error as error:
        print(error.message, file=sys.stderr)
    loop.quit()


def call(path, interface, method, arguments, then=None):
    if then:
        # A minute and a half: some devices want a code typed.
        bus.call("org.bluez", path, interface, method, arguments, None, Gio.DBusCallFlags.NONE, 90000, None, then)
    else:
        bus.call_sync("org.bluez", path, interface, method, arguments, None, Gio.DBusCallFlags.NONE, 5000, None)


bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
bus.register_object(AGENT, Gio.DBusNodeInfo.new_for_xml(INTERFACE).interfaces[0], asked, None, None)
try:
    call("/org/bluez", "org.bluez.AgentManager1", "RegisterAgent", GLib.Variant("(os)", (AGENT, "KeyboardDisplay")))
    GLib.io_add_watch(open(0, "rb", buffering=0), GLib.PRIORITY_DEFAULT, GLib.IOCondition.IN | GLib.IOCondition.HUP, answered)
    call(device, "org.bluez.Device1", "Pair", None, paired)
    loop.run()
except GLib.Error as error:
    print(error.message, file=sys.stderr)
sys.exit(code)
