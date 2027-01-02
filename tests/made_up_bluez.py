#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""A BlueZ that does not exist, for the tests.

    made_up_bluez.py STATE          an adapter and four new devices that ask for different things as they are paired
    made_up_bluez.py STATE none     no adapter and no devices

What it is told to do as devices are paired or switched goes to STATE/told, and what is asked of connections and of
looking for devices to STATE/calls. A test changes it with the method org.mgem.Test.Do of the object "/", one line:

    adapter [off]                   an adapter comes, or goes with its devices
    device N NAME ICON [PERCENT]    a paired device comes, with a battery when a percentage is given; ICON - is none
    gone N                          it is taken away
    set N|adapter PROPERTY VALUE    a property changes; true and false are themselves, the rest is text
    battery N PERCENT               its battery tells another
    connect N ok|fail|hang|busy     what becomes of its next calls to connect; busy says no and connects soon after
    strangers COUNT                 that many devices that are not paired come
    exchange                        another adapter takes the place of the first, without devices
    refuse                          switching the adapter is refused from now on

The underscores of NAME and VALUE stand for spaces."""
import sys

from gi.repository import Gio, GLib

STATE = sys.argv[1]
ADAPTER = "/org/bluez/hci0"
XML = """<node><interface name="org.freedesktop.DBus.ObjectManager">
<method name="GetManagedObjects"><arg type="a{oa{sa{sv}}}" direction="out"/></method></interface>
<interface name="org.mgem.Test"><method name="Do"><arg type="s" direction="in"/></method></interface>
<interface name="org.bluez.AgentManager1"><method name="RegisterAgent"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
<method name="RequestDefaultAgent"><arg type="o" direction="in"/></method></interface>
<interface name="org.bluez.Adapter1"><method name="StartDiscovery"/><method name="StopDiscovery"/>
<method name="RemoveDevice"><arg type="o" direction="in"/></method></interface>
<interface name="org.bluez.Device1"><method name="Pair"/><method name="CancelPairing"/><method name="Connect"/><method name="Disconnect"/></interface>
<interface name="org.bluez.Battery1"/>
<interface name="org.freedesktop.DBus.Properties"><method name="GetAll"><arg type="s" direction="in"/><arg type="a{sv}" direction="out"/></method>
<method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
<method name="Set"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="in"/></method></interface></node>"""
INTERFACES = {one.name: one for one in Gio.DBusNodeInfo.new_for_xml(XML).interfaces}
agents = {}
# By path, the properties of each of its interfaces.
objects = {}
# The numbers under which each is registered on the bus.
registered = {}
# What becomes of a call to connect, by path, and the calls that are not answered yet.
answers = {}
waiting = {}
# Not empty once the switch is refused.
refusing = []


def variant(value):
    return value if isinstance(value, GLib.Variant) else GLib.Variant("b" if isinstance(value, bool) else "s", value)


def values(path):
    return {interface: {key: variant(value) for key, value in properties.items()}
            for interface, properties in objects[path].items()}


def note(file, text):
    with open(f"{STATE}/{file}", "a") as out:
        print(text, file=out)


def told(text):
    note("told", text)


def short(path):
    return path.rsplit("/", 1)[1]


def export(path, interface, properties):
    """Puts an interface on the bus, and the object if it is new, and tells of it."""
    if path not in objects:
        objects[path] = {}
        properties_interface = INTERFACES["org.freedesktop.DBus.Properties"]
        registered[path] = [bus.register_object(path, properties_interface, called, None, None)]
    objects[path][interface] = properties
    registered[path].append(bus.register_object(path, INTERFACES[interface], called, None, None))
    bus.emit_signal(None, "/", "org.freedesktop.DBus.ObjectManager", "InterfacesAdded",
                    GLib.Variant("(oa{sa{sv}})", (path, {interface: values(path)[interface]})))


def withdraw(path):
    if path not in objects:
        return
    for number in registered.pop(path):
        bus.unregister_object(number)
    interfaces = list(objects.pop(path))
    bus.emit_signal(None, "/", "org.freedesktop.DBus.ObjectManager", "InterfacesRemoved",
                    GLib.Variant("(oas)", (path, interfaces)))


def change(path, key, value, interface=None):
    interface = interface or next(iter(objects[path]))
    objects[path][interface][key] = value
    bus.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                    GLib.Variant("(sa{sv}as)", (interface, {key: variant(value)}, [])))


def add_adapter(path=ADAPTER):
    if path in objects:
        return
    export(path, "org.bluez.Adapter1", {
        "Address": "00:00:00:00:00:01", "Name": "made-up", "Alias": "made-up", "Powered": True, "PowerState": "on",
        "Discovering": False, "Discoverable": False, "Pairable": False,
        "DiscoverableTimeout": GLib.Variant("u", 0), "PairableTimeout": GLib.Variant("u", 0)})


def device(number):
    return f"{ADAPTER}/dev_AA_00_00_00_00_{int(number):02}"


def add_device(number, name, icon, paired, percent=None):
    path = device(number)
    export(path, "org.bluez.Device1", {
        "Address": f"AA:00:00:00:00:{int(number):02}", "Name": name, "Alias": name, "Icon": icon, "Paired": paired,
        "Bonded": paired, "Trusted": paired, "Blocked": False, "Connected": False, "WakeAllowed": False,
        "Adapter": GLib.Variant("o", ADAPTER)})
    if percent is not None:
        battery(path, percent)


def battery(path, percent):
    value = GLib.Variant("y", int(percent))
    if "org.bluez.Battery1" in objects[path]:
        change(path, "Percentage", value, "org.bluez.Battery1")
    else:
        export(path, "org.bluez.Battery1", {"Percentage": value})


def give_up(path):
    """Answers the calls to connect that are waiting."""
    for invocation in waiting.pop(path, []):
        invocation.return_dbus_error("org.bluez.Error.Failed", "br-connection-canceled")


def run(line):
    word, *rest = line.split()
    if word == "adapter" and rest:
        for path in sorted(objects, key=len, reverse=True):
            give_up(path)
            withdraw(path)
    elif word == "adapter":
        add_adapter()
    elif word == "strangers":
        for number in range(100, 100 + int(rest[0])):
            add_device(number, f"Stranger {number}", "", False)
    elif word == "exchange":
        add_adapter("/org/bluez/hci1")
        withdraw(ADAPTER)
    elif word == "refuse":
        refusing.append(True)
    elif word == "device":
        number, name, icon, *percent = rest
        add_device(number, name.replace("_", " "), "" if icon == "-" else icon, True, *percent)
    elif word == "gone":
        give_up(device(rest[0]))
        withdraw(device(rest[0]))
    elif word == "set":
        which, key, value = rest
        value = {"true": True, "false": False}.get(value, value.replace("_", " "))
        change(ADAPTER if which == "adapter" else device(which), key, value)
    elif word == "battery":
        battery(device(rest[0]), rest[1])
    elif word == "connect":
        answers[device(rest[0])] = rest[1]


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

    name = objects[path]["org.bluez.Device1"]["Name"]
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
        result = GLib.Variant("(v)", (values(path)[given[0]][given[1]],))
    elif method == "Do":
        run(given[0])
    elif method == "Set":
        told(f"{short(path)} {given[1]} {given[2]}")
        if given[1] == "Powered" and refusing:
            invocation.return_dbus_error("org.bluez.Error.Blocked", "Blocked")
            return
        change(path, given[1], given[2], given[0])
        if given[1] == "Powered":
            change(path, "PowerState", "on" if given[2] else "off", given[0])
            for one in [one for one in objects if one != path and not given[2]]:
                give_up(one)
                change(one, "Connected", False, "org.bluez.Device1")
    elif method == "RegisterAgent":
        agents[sender] = given[0]
    elif method == "RequestDefaultAgent":
        told("default agent")
    elif method in ("StartDiscovery", "StopDiscovery"):
        note("calls", method)
        change(path, "Discovering", method == "StartDiscovery")
    elif method == "RemoveDevice":
        told(f"remove {short(given[0])}")
        change(given[0], "Paired", False)
        change(given[0], "Connected", False)
    elif method == "Connect":
        note("calls", f"Connect {short(path)}")
        becomes = answers.get(path, "ok")
        if becomes == "hang":
            waiting.setdefault(path, []).append(invocation)
            return
        if becomes == "fail":
            invocation.return_dbus_error("org.bluez.Error.Failed", "br-connection-page-timeout")
            return
        if becomes == "busy":
            GLib.timeout_add(700, lambda: change(path, "Connected", True))
            invocation.return_dbus_error("org.bluez.Error.InProgress", "br-connection-busy")
            return
        change(path, "Connected", True)
    elif method == "Disconnect":
        note("calls", f"Disconnect {short(path)}")
        give_up(path)
        change(path, "Connected", False)
    elif method == "Pair":
        pair(sender, path, invocation)
        return
    invocation.return_value(result)


bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
bus.register_object("/", INTERFACES["org.freedesktop.DBus.ObjectManager"], called, None, None)
bus.register_object("/", INTERFACES["org.mgem.Test"], called, None, None)
bus.register_object("/org/bluez", INTERFACES["org.bluez.AgentManager1"], called, None, None)
if sys.argv[2:] != ["none"]:
    add_adapter()
    for number, (name, icon) in enumerate((("Ears", "audio-headphones"), ("Keys", "input-keyboard"),
                                           ("Phone", "phone"), ("Radio", "audio-card")), 1):
        add_device(number, name, icon, False)
Gio.bus_own_name_on_connection(bus, "org.bluez", Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
