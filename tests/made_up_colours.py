#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""An AccountsService that does not exist and has only what MGEM's login screen asks for: the colours of each account.
It keeps them in the folder that is its argument, each in a file named by the number of the account, as GLib writes a
tuple. Each time some are set a line comes in the file told. While there is a file called slow, an answer takes as many
seconds as it says."""
import os
import sys
import time

from gi.repository import Gio, GLib

STATE = sys.argv[1]
XML = """<node><interface name="org.freedesktop.Accounts"><method name="FindUserById"><arg type="x" direction="in"/>
<arg type="o" direction="out"/></method></interface><interface name="org.freedesktop.DBus.Properties">
<method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
<method name="Set"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="in"/></method>
</interface></node>"""
ACCOUNTS, PROPERTIES = Gio.DBusNodeInfo.new_for_xml(XML).interfaces
FORM = GLib.VariantType("(uuuuuuuu)")
known = set()


def called(_bus, _sender, path, _interface, name, given, invocation):
    if os.path.exists(f"{STATE}/slow"):
        time.sleep(float(open(f"{STATE}/slow").read()))
    if name == "FindUserById":
        path = f"/org/freedesktop/Accounts/User{given[0]}"
        if path not in known:
            known.add(path)
            bus.register_object(path, PROPERTIES, called, None, None)
        invocation.return_value(GLib.Variant("(o)", (path,)))
        return
    file = f"{STATE}/{path.rpartition('User')[2]}"
    if name == "Get":
        kept = open(file).read() if os.path.exists(file) else "(0, 0, 0, 0, 0, 0, 0, 0)"
        invocation.return_value(GLib.Variant.new_tuple(GLib.Variant("v", GLib.Variant.parse(FORM, kept))))
        return
    value = given.get_child_value(2).get_variant()
    assert value.is_of_type(FORM) and given.unpack()[:2] == ("org.mgem.LoginScreen", "Colours")
    with open(file, "w") as kept, open(f"{STATE}/told", "a") as told:
        kept.write(value.print_(False))
        print(value.print_(False), file=told)
    invocation.return_value(None)


bus = Gio.DBusConnection.new_for_address_sync(
    os.environ["DBUS_SYSTEM_BUS_ADDRESS"],
    Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
bus.register_object("/org/freedesktop/Accounts", ACCOUNTS, called, None, None)
Gio.bus_own_name_on_connection(bus, "org.freedesktop.Accounts", Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
