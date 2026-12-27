#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""A polkit that does not exist, for the tests: the authority on the bus, and the helper that
checks a password, on its socket. It asks for a password when there is a file called ask, with
the message in it, and writes what came of it to the file told. A service on the bus that asks
is told yes, for changes to fingerprints only after the password, which is "open sesame".

While there is a file called has-reader, it is fprintd as well, with a stored finger, and a check waits for
a finger first, unless another one has the reader. The word in the file touch, "right" or "wrong", is a
finger on it. As with the real one, a check that was left keeps the reader until it is touched."""
import os
import socket
import sys
import threading
import time

from gi.repository import Gio, GLib

STATE = sys.argv[1]
SOCKET = "/run/polkit/agent-helper.socket"
NAME = "org.freedesktop.PolicyKit1"
AUTHORITY = f"""<node><interface name="{NAME}.Authority">
<method name="RegisterAuthenticationAgentWithOptions"><arg type="(sa{{sv}})" direction="in"/>
<arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="a{{sv}}" direction="in"/></method>
<method name="RegisterAuthenticationAgent"><arg type="(sa{{sv}})" direction="in"/>
<arg type="s" direction="in"/><arg type="s" direction="in"/></method>
<method name="CheckAuthorization"><arg type="(sa{{sv}})" direction="in"/><arg type="s" direction="in"/>
<arg type="a{{ss}}" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/>
<arg type="(bba{{ss}})" direction="out"/></method>
<method name="CancelCheckAuthorization"><arg type="s" direction="in"/></method>
<method name="UnregisterAuthenticationAgent"><arg type="(sa{{sv}})" direction="in"/><arg type="s" direction="in"/></method>
<property name="BackendName" type="s" access="read"/><property name="BackendVersion" type="s" access="read"/>
<property name="BackendFeatures" type="u" access="read"/><signal name="Changed"/></interface></node>"""
agent = None
reader = threading.Lock()
FPRINT = """<node><interface name="net.reactivated.Fprint.Manager">
<method name="GetDefaultDevice"><arg type="o" direction="out"/></method></interface>
<interface name="net.reactivated.Fprint.Device">
<method name="ListEnrolledFingers"><arg type="s" direction="in"/><arg type="as" direction="out"/></method>
<method name="Claim"><arg type="s" direction="in"/></method><method name="Release"/></interface></node>"""
has_reader = False


def told(text):
    with open(f"{STATE}/told", "a") as file:
        print(text, file=file)


def helper():
    """Speaks as polkit-agent-helper-1 does: the account and the cookie come first."""
    server = socket.socket(socket.AF_UNIX)
    server.bind(SOCKET)
    server.listen()
    while True:
        client, _ = server.accept()
        threading.Thread(target=check, args=(client.makefile("rw"),), daemon=True).start()


def check(line):
    try:
        account, cookie = line.readline().strip(), line.readline().strip()
        told(f"check {account} {cookie}")
        if os.path.exists(f"{STATE}/has-reader") and reader.acquire(blocking=False):
            try:
                if touched(line):
                    line.write("SUCCESS\n")
                    line.flush()
                    told("finger")
                    return
            finally:
                reader.release()
        line.write("PAM_PROMPT_ECHO_OFF Password: \n")
        line.flush()
        answer = line.readline()
        if not answer:
            told("gone")
            return
        line.write("SUCCESS\n" if answer.strip() == "open sesame" else "FAILURE\n")
        line.flush()
        told("right" if answer.strip() == "open sesame" else "wrong")
    except OSError:
        told("gone")


def touched(line):
    """Whether the right finger was put on the reader, before three wrong ones."""
    for _ in range(3):
        line.write("PAM_TEXT_INFO Place your right index finger on the fingerprint reader\n")
        line.flush()
        while not os.path.exists(f"{STATE}/touch"):
            time.sleep(0.05)
        with open(f"{STATE}/touch") as file:
            right = file.read().strip() == "right"
        os.remove(f"{STATE}/touch")
        if right:
            return True
        line.write("PAM_ERROR_MSG Failed to match fingerprint\n")
        line.flush()
    return False


def called(connection, sender, path, interface, method, values, invocation):
    global agent
    if method.startswith("Register"):
        agent = (sender, values.unpack()[2])
        told("registered")
    if method != "CheckAuthorization":
        invocation.return_value(None)
        return

    def give(allowed):
        invocation.return_value(GLib.Variant("((bba{ss}))", ((allowed, False, {}),)))

    action = values.unpack()[1]
    if action.endswith(".enroll"):
        begin(connection, action, give)
    else:
        give(True)


def begin(connection, message, give=lambda allowed: None):
    """Has the agent ask for a password."""
    def answered(connection, result):
        try:
            connection.call_finish(result)
        except GLib.Error:
            told(f"refused {message}")
            give(False)
            return
        told(f"done {message}")
        give(True)

    people = [("unix-user", {"uid": GLib.Variant("u", uid)}) for uid in (os.getuid(), 0)]
    connection.call(agent[0], agent[1], f"{NAME}.AuthenticationAgent", "BeginAuthentication",
                    GLib.Variant("(sssa{ss}sa(sa{sv}))", ("org.mgem.test", message, "", {}, f"cookie-{message[:5]}", people)),
                    None, Gio.DBusCallFlags.NONE, 60000, None, answered)


def reader_called(connection, sender, path, interface, method, values, invocation):
    if method == "Claim" and reader.locked():
        invocation.return_dbus_error("net.reactivated.Fprint.Error.AlreadyInUse", "Taken")
    else:
        invocation.return_value({"GetDefaultDevice": GLib.Variant("(o)", ("/net/reactivated/Fprint/Device/0",)),
                                 "ListEnrolledFingers": GLib.Variant("(as)", (["right-index-finger"],))}.get(method))


def look(connection):
    global has_reader
    if not has_reader and os.path.exists(f"{STATE}/has-reader"):
        has_reader = True
        manager, device = Gio.DBusNodeInfo.new_for_xml(FPRINT).interfaces
        connection.register_object("/net/reactivated/Fprint/Manager", manager, reader_called, None, None)
        connection.register_object("/net/reactivated/Fprint/Device/0", device, reader_called, None, None)
        Gio.bus_own_name_on_connection(connection, "net.reactivated.Fprint", Gio.BusNameOwnerFlags.NONE, None, None)
    ask = f"{STATE}/ask"
    if agent and os.path.exists(ask):
        with open(ask) as file:
            message = file.read().strip()
        os.remove(ask)
        begin(connection, message)
    return True


def ready(connection, name):
    interface = Gio.DBusNodeInfo.new_for_xml(AUTHORITY).interfaces[0]
    values = {"BackendName": GLib.Variant("s", "test"), "BackendVersion": GLib.Variant("s", "1"),
              "BackendFeatures": GLib.Variant("u", 0)}
    connection.register_object("/org/freedesktop/PolicyKit1/Authority", interface, called,
                               lambda *its: values[its[4]], None)
    GLib.timeout_add(100, look, connection)


threading.Thread(target=helper, daemon=True).start()
Gio.bus_own_name(Gio.BusType.SYSTEM, NAME, Gio.BusNameOwnerFlags.NONE, ready, None, None)
GLib.MainLoop().run()
