#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""A firewalld, an AccountsService, a timedated and a localed that do not exist, for the tests. They write what
they are told to do to the file told, and refuse while there is a file called refuse. While there is a file called
in-use, a full name is not changed, as when usermod fails.

The made-up pkexec changes an account by the method AsRoot of AccountsService, which the real one does not have. A
change that mgem-service makes without the real AccountsService shows half a second later here too. localed keeps what
is set in the file locale.conf, a line for each, which another may write too."""
import os
import subprocess
import sys

from gi.repository import Gio, GLib

STATE = sys.argv[1]
FIREWALL, ACCOUNTS, TIME = "org.fedoraproject.FirewallD1", "org.freedesktop.Accounts", "org.freedesktop.timedate1"
LOCALE = "org.freedesktop.locale1"


def method(name, given="", result=""):
    arguments = "".join(f'<arg type="{kind}" direction="in"/>' for kind in given.split())
    arguments += "".join(f'<arg type="{kind}" direction="out"/>' for kind in result.split())
    return f'<method name="{name}">{arguments}</method>'


XML = f"""<node><interface name="{FIREWALL}">{method("getDefaultZone", "", "s")}{method("listServices", "", "as")}
{method("getServiceSettings2", "s", "a{sv}")}{method("setDefaultZone", "s")}</interface>
<interface name="{FIREWALL}.zone">{method("getActiveZones", "", "a{sa{sas}}")}{method("getZoneSettings2", "s", "a{sv}")}{method("addService", "s s i", "s")}{method("removeService", "s s", "s")}
{method("removePort", "s s s", "s")}{method("getZones", "", "as")}</interface>
<interface name="{FIREWALL}.config">{method("getZoneByName", "s", "o")}</interface>
<interface name="{FIREWALL}.config.zone">{method("getSettings2", "", "a{sv}")}{method("addService", "s")}{method("removeService", "s")}{method("removePort", "s s")}</interface>
<interface name="{ACCOUNTS}">{method("ListCachedUsers", "", "ao")}{method("AsRoot", "as")}</interface>
<interface name="{ACCOUNTS}.User">{method("SetRealName", "s")}{method("SetIconFile", "s")}</interface>
<interface name="{TIME}">{method("SetTimezone", "s b")}{method("SetNTP", "b b")}{method("SetTime", "x b b")}</interface>
<interface name="{LOCALE}">{method("SetLocale", "as b")}</interface>
<interface name="org.freedesktop.DBus.Properties">{method("GetAll", "s", "a{sv}")}</interface></node>"""
INTERFACES = {one.name: one for one in Gio.DBusNodeInfo.new_for_xml(XML).interfaces}
usual = "public"
services, ports = ["ssh"], [("1025-65535", "tcp")]
later_services, later_ports = ["ssh"], [("1025-65535", "tcp")]
users = {}
time = {"Timezone": GLib.Variant("s", "Europe/Stockholm"), "NTP": GLib.Variant("b", True), "CanNTP": GLib.Variant("b", True)}


def add_user(number, name, admin, real=""):
    path = f"/org/freedesktop/Accounts/User{number}"
    users[path] = {"Uid": GLib.Variant("t", number), "UserName": GLib.Variant("s", name), "RealName": GLib.Variant("s", real),
                   "AccountType": GLib.Variant("i", admin), "Locked": GLib.Variant("b", False),
                   "HomeDirectory": GLib.Variant("s", f"/home/{name}"), "SystemAccount": GLib.Variant("b", False),
                   "Shell": GLib.Variant("s", "/usr/bin/bash"), "PasswordMode": GLib.Variant("i", 0), "LoginTime": GLib.Variant("x", 0)}
    for name in (f"{ACCOUNTS}.User", "org.freedesktop.DBus.Properties"):
        bus.register_object(path, INTERFACES[name], called, None, None)
    return path


def as_root(what, name, *more):
    if what == "user-add":
        add_user(1000 + len(users), name, int(more[0] == "admin"), more[-1])
        return False
    path = next(path for path, facts in users.items() if facts["UserName"].unpack() == name)
    if what == "user-remove":
        users.pop(path)
    elif what in ("user-admin", "user-standard"):
        users[path]["AccountType"] = GLib.Variant("i", int(what == "user-admin"))
    elif what == "user-name":
        users[path]["RealName"] = GLib.Variant("s", more[1])
    elif what in ("user-lock", "user-unlock"):
        users[path]["Locked"] = GLib.Variant("b", what == "user-lock")
    elif what == "user-shell":
        users[path]["Shell"] = GLib.Variant("s", more[1])
    return False


def told(text):
    with open(f"{STATE}/told", "a") as file:
        print(text, file=file)


def zone_in_use():
    """The one nmcli's stand-in has given the network, or home."""
    try:
        with open(f"{STATE}/zone") as file:
            return file.read().strip()
    except OSError:
        return "home"


def localed():
    try:
        with open(f"{STATE}/locale.conf") as file:
            lines = file.read().splitlines()
    except OSError:
        lines = []
    return {"Locale": GLib.Variant("as", lines)}


def called(_bus, _sender, path, interface, name, given, invocation):
    global usual
    given = given.unpack()
    later = path.endswith("/zone") or path.endswith("/config")
    settings = lambda names, open: ("a{sv}", {"target": GLib.Variant("s", "default"), "services": GLib.Variant("as", names),
                                              "ports": GLib.Variant("a(ss)", open)})
    reads = {"getDefaultZone": ("s", usual), "listServices": ("as", ["http", "samba", "ssh"]),
             "getActiveZones": ("a{sa{sas}}", {zone_in_use(): {"interfaces": ["wlan0"]}, "airport": {"interfaces": ["virbr0"]}}),
             "getZones": ("as", ["trusted", "public", "home", "airport"]),
             "getZoneSettings2": settings(services, ports), "getSettings2": settings(later_services, later_ports),
             "getServiceSettings2": settings([], [("8080", "tcp")]), "getZoneByName": ("o", "/org/fedoraproject/FirewallD1/config/zone"),
             "ListCachedUsers": ("ao", list(users)), "GetAll": ("a{sv}", time if path.endswith("timedate1") else localed() if path.endswith("locale1")
                        else users.get(path, {}))}
    if name == "getZoneSettings2" and given[0] == "trusted":
        reads[name][1]["target"] = GLib.Variant("s", "ACCEPT")
    if name == "getZoneSettings2" and given[0] == "public":
        reads[name] = settings(["ssh"], [])
    if name in reads:
        kind, value = reads[name]
        invocation.return_value(GLib.Variant(f"({kind})", (value,)))
        return
    if name == "AsRoot":
        if given[0][0] in ("user-add", "user-name"):
            as_root(*given[0])
        else:
            GLib.timeout_add(500, as_root, *given[0])
        invocation.return_value(None)
        return
    if os.path.exists(f"{STATE}/refuse"):
        # localed refuses as systemd does, and so when the prompt for the password is closed.
        refusal = ("org.freedesktop.DBus.Error.InteractiveAuthorizationRequired" if interface == LOCALE
                   else "org.fedoraproject.slip.dbus.service.PolKit.NotAuthorizedException")
        invocation.return_dbus_error(refusal, "no")
        return
    if name == "SetRealName" and os.path.exists(f"{STATE}/in-use"):
        invocation.return_dbus_error(f"{ACCOUNTS}.Error.Failed", "running 'usermod' failed: the account is in use")
        return
    told(f"{'later ' if later else ''}{name} {' '.join(map(str, given))}")
    result = None
    if name == "setDefaultZone":
        usual = given[0]
    if interface == f"{FIREWALL}.zone":
        if name == "addService":
            services.append(given[1])
        elif name == "removeService":
            services.remove(given[1])
        else:
            ports.clear()
        result = GLib.Variant("(s)", (given[0],))
    elif interface == f"{FIREWALL}.config.zone":
        if name == "addService":
            later_services.append(given[0])
        elif name == "removeService":
            later_services.remove(given[0])
        else:
            later_ports.clear()
    elif name == "SetLocale":
        with open(f"{STATE}/locale.conf", "w") as file:
            file.writelines(f"{line}\n" for line in given[0])
    elif name == "SetTimezone":
        time["Timezone"] = GLib.Variant("s", given[0])
    elif name == "SetNTP":
        time["NTP"] = GLib.Variant("b", given[0])
    elif name == "SetRealName":
        users[path]["RealName"] = GLib.Variant("s", given[0])
    elif name == "SetIconFile":
        subprocess.run(["keep-face", given[0], users[path]["UserName"].get_string()], check=True)
    invocation.return_value(result)


bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
for place, names in (("", ["", ".zone"]), ("/config", [".config"]), ("/config/zone", [".config.zone"])):
    for one in names:
        bus.register_object(f"/org/fedoraproject/FirewallD1{place}", INTERFACES[FIREWALL + one], called, None, None)
bus.register_object("/org/freedesktop/Accounts", INTERFACES[ACCOUNTS], called, None, None)
for one in (TIME, "org.freedesktop.DBus.Properties"):
    bus.register_object("/org/freedesktop/timedate1", INTERFACES[one], called, None, None)
for one in (LOCALE, "org.freedesktop.DBus.Properties"):
    bus.register_object("/org/freedesktop/locale1", INTERFACES[one], called, None, None)
add_user(1000, "dev", 1)
add_user(1001, "child", 0)
for one in (FIREWALL, ACCOUNTS, TIME, LOCALE):
    Gio.bus_own_name_on_connection(bus, one, Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
