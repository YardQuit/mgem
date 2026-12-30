#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""A BlueZ that does not exist, for the tests, with an adapter and four devices that ask for
different things as they are paired. It writes what it is told to do to the file told."""
import sys

from gi.repository import Gio, GLib

STATE = sys.argv[1]
ADAPTER = "/org/bluez/hci0"
XML = """<node><interface name="org.freedesktop.DBus.ObjectManager">
<method name="GetManagedObjects"><arg type="a{oa{sa{sv}}}" direction="out"/></method></interface>
<interface name="org.bluez.AgentManager1"><method name="RegisterAgent"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
<method name="RequestDefaultAgent"><arg type="o" direction="in"/></method></interface>
<interface name="org.bluez.Adapter1"><method name="StartDiscovery"/><method name="StopDiscovery"/>
<method name="RemoveDevice"><arg type="o" direction="in"/></method></interface>
<interface name="org.bluez.Device1"><method name="Pair"/><method name="CancelPairing"/><method name="Connect"/><method name="Disconnect"/></interface>
<interface name="org.freedesktop.DBus.Properties"><method name="GetAll"><arg type="s" direction="in"/><arg type="a{sv}" direction="out"/></method>
<method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
<method name="Set"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="in"/></method></interface></node>"""
INTERFACES = {one.name: one for one in Gio.DBusNodeInfo.new_for_xml(XML).interfaces}
agents = {}
objects = {ADAPTER: ("org.bluez.Adapter1", {"Address": "00:00:00:00:00:01", "Name": "made-up", "Alias": "made-up", "Powered": True,
                                            "PowerState": "on", "Discovering": False, "Discoverable": False, "Pairable": False,
                                            "DiscoverableTimeout": GLib.Variant("u", 0), "PairableTimeout": GLib.Variant("u", 0)})}
for number, (name, icon) in enumerate((("Ears", "audio-headphones"), ("Keys", "input-keyboard"), ("Phone", "phone"), ("Radio", "audio-card")), 1):
    objects[f"{ADAPTER}/dev_AA_00_00_00_00_0{number}"] = ("org.bluez.Device1", {
        "Address": f"AA:00:00:00:00:0{number}", "Name": name, "Alias": name, "Icon": icon, "Paired": False, "Bonded": False,
        "Trusted": False, "Blocked": False, "Connected": False, "WakeAllowed": False, "Adapter": GLib.Variant("o", ADAPTER)})


def variant(value):
    return value if isinstance(value, GLib.Variant) else GLib.Variant("b" if isinstance(value, bool) else "s", value)


def values(path):
    interface, properties = objects[path]
    return {interface: {key: variant(value) for key, value in properties.items()}}


def told(text):
    with open(f"{STATE}/told", "a") as file:
        print(text, file=file)


def change(path, key, value):
    objects[path][1][key] = value
    bus.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                    GLib.Variant("(sa{sv}as)", (objects[path][0], {key: variant(value)}, [])))


def pair(sender, path, invocation):
    """Asks the agent of whoever wants to pair, as BlueZ does."""
    def ask(method, arguments, then):
        def done(source, result):
            try:
                answer = source.call_finish(result).unpack()
            except GLib.Error:
                answer = None
            told(f"{method} {answer}")
            verdict = then(answer)
            if verdict is None:
                return
            if verdict:
                change(path, "Paired", True)
                invocation.return_value(None)
            else:
                # With a character that turns the direction of the text, which must not reach the log.
                invocation.return_dbus_error("org.bluez.Error.AuthenticationFailed", "Authentication \u202eFailed")
        bus.call(sender, agents[sender], "org.bluez.Agent1", method, arguments, None, Gio.DBusCallFlags.NONE, 30000, None, done)

    name = objects[path][1]["Name"]
    if name == "Ears":
        # One that nobody asked for, about another device.
        ask("RequestConfirmation", GLib.Variant("(ou)", (f"{ADAPTER}/dev_AA_00_00_00_00_03", 1)), lambda answer: None if answer is None else False)
        # And one that comes only when the other side begins.
        ask("RequestAuthorization", GLib.Variant("(o)", (path,)), lambda answer: answer is None)
    elif name == "Keys":
        ask("DisplayPasskey", GLib.Variant("(ouq)", (path, 1234, 0)), lambda answer: False)
    elif name == "Phone":
        ask("RequestConfirmation", GLib.Variant("(ou)", (path, 4321)), lambda answer: answer is not None)
    else:
        ask("RequestPinCode", GLib.Variant("(o)", (path,)), lambda answer: answer == ("0000",))


def called(_bus, sender, path, interface, method, given, invocation):
    given = given.unpack()
    result = None
    if method == "GetManagedObjects":
        result = GLib.Variant("(a{oa{sa{sv}}})", ({one: values(one) for one in objects},))
    elif method == "GetAll":
        result = GLib.Variant("(a{sv})", (values(path).get(given[0], {}),))
    elif method == "Get":
        result = GLib.Variant("(v)", (variant(objects[path][1][given[1]]),))
    elif method == "Set":
        told(f"{path.rsplit('/', 1)[1]} {given[1]} {given[2]}")
        change(path, given[1], given[2])
    elif method == "RegisterAgent":
        agents[sender] = given[0]
    elif method == "RequestDefaultAgent":
        told("default agent")
    elif method in ("StartDiscovery", "StopDiscovery"):
        change(path, "Discovering", method == "StartDiscovery")
    elif method == "RemoveDevice":
        told(f"remove {given[0].rsplit('/', 1)[1]}")
        change(given[0], "Paired", False)
        change(given[0], "Connected", False)
    elif method in ("Connect", "Disconnect"):
        change(path, "Connected", method == "Connect")
    elif method == "Pair":
        pair(sender, path, invocation)
        return
    invocation.return_value(result)


bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
bus.register_object("/", INTERFACES["org.freedesktop.DBus.ObjectManager"], called, None, None)
bus.register_object("/org/bluez", INTERFACES["org.bluez.AgentManager1"], called, None, None)
for place, (kind, _) in objects.items():
    bus.register_object(place, INTERFACES[kind], called, None, None)
    bus.register_object(place, INTERFACES["org.freedesktop.DBus.Properties"], called, None, None)
Gio.bus_own_name_on_connection(bus, "org.bluez", Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
