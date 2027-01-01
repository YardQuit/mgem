#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Looks after the VPNs that NetworkManager has, for the VPN window. It reads requests from its standard input, a JSON
object on each line with an "id", and what is to be done as "do":

    look        path        reads a file from outside: "kind", "name", "left", what is left out, and of what is told
                            of a VPN "login", "everything", "carries", "stops" and "dns"
    key         private     takes the key of this computer for a VPN that is to be made, or makes one when that is null,
                            and answers the public key that belongs to it as "text"
    make        kind name given    looks at what was typed as at a file, with that key. vpnmake.py says what is "given"
    add         name        has NetworkManager keep what was looked at last, for this person alone: "uuid"
    connect, disconnect, remove   uuid
    change      uuid        and "autoconnect", "everything", "tailscale" or "keep", true or false, or the "username"
    public      uuid        the public key that belongs to a WireGuard VPN, as "text"
    answer      text        what was asked for, or null to give up
    exit                    sees again whether Tailscale takes everything

Each is answered by a line with its id, and a "problem", a word, when it was not done. In between come other lines:

    state       "vpns", "running", whether NetworkManager is, "openvpn", whether that can be used, and "tailscale", null
                where it is not installed, "exit" when an exit node of it takes everything, or "beside"
    asked       null, or the "uuid" of a VPN that wants a "secret", by the name that NetworkManager has for it, and
                whether it is wanted "again"
    failed      the "uuid" of a VPN that did not connect or was cut off, and the "reason"

A VPN has a "uuid", a "name", a "kind" ("wireguard", "openvpn" or "other") and a "state" ("up", "changing" or "down");
"foreign", whether another program made it; "autoconnect"; "everything", whether it is for all addresses and not for
certain networks; "carries", for IPv4 and IPv6 whether all of it goes through, and "dns", whether it has a server for
names, null where only the server of the VPN knows; "stops", for IPv4 and IPv6 whether what is not carried is stopped;
"inside", whether Tailscale goes through it; "login", whether it asks for a password, and "keep", whether that is kept;
"username", null where none is wanted; "apart", whether it uses files that are not deleted with it; "named", whether the
server of a WireGuard VPN is found by a name; "silent", whether the server does not answer; and "addresses", those that
this computer has in it while it is up.

NetworkManager keeps the connections in files that only root can read. Passwords and keys come by standard input and go
to it over the bus. They are in no command, no answer and no message of an error.

To change a VPN that is there, or to see its key, can need an administrator's password, which polkit remembers for the
process that asked. This one takes requests as long as the window is open, so each of those goes to a process of its
own, mgem-change. What is left here needs no password of somebody at the computer: a new VPN is for one person alone."""
import contextlib
import ctypes
import glob
import ipaddress
import json
import os
import pwd
import re
import resource
import shutil
import sys
import time
import traceback

import gi

gi.require_version("NM", "1.0")
from gi.repository import Gio, GLib, NM  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, "../Keys")]
sys.dont_write_bytecode = True
import laying  # noqa: E402
import vpnfile  # noqa: E402
import vpnmake  # noqa: E402
from keeping import Refused, clear, run, save, seen, workplace  # noqa: E402

NAME, PATH = "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager"
AGENT = NAME + ".SecretAgent"
AGENT_XML = f"""<node><interface name="{AGENT}">
<method name="GetSecrets"><arg type="a{{sa{{sv}}}}" direction="in"/><arg type="o" direction="in"/>
<arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="u" direction="in"/>
<arg type="a{{sa{{sv}}}}" direction="out"/></method>
<method name="CancelGetSecrets"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
<method name="SaveSecrets"><arg type="a{{sa{{sv}}}}" direction="in"/><arg type="o" direction="in"/></method>
<method name="DeleteSecrets"><arg type="a{{sa{{sv}}}}" direction="in"/><arg type="o" direction="in"/></method>
</interface></node>"""
# NetworkManager's flags: a person may be asked; to the disk, and not connected by itself; and what is kept or not.
MAY_ASK, ADD, TO_DISK = 0x1, 0x1 | 0x20, 0x1
KEPT, UNKEPT = "0", "2"
# What makes calls in a process of its own, and how many seconds a person may look for the password.
CHANGE, LOOKING = "/usr/libexec/mgem-change", 300
PR_SET_DUMPABLE = 4
SECRETS = ("password", "cert-pass", "http-proxy-password")
# Where its import and other programs keep the certificates for OpenVPN, which SELinux lets NetworkManager read.
PARTS = os.path.join(GLib.get_user_data_dir(), "networkmanagement/certificates/nm-openvpn")
OUR_PART = re.compile(r"mgem-([0-9a-f-]{36})-[a-z0-9-]+\.pem")
# A file by such a name says that a VPN is being added on the computer whose number is in it.
ADDING = re.compile(r"mgem-([0-9a-f-]{36})\.adding")
MOST_NAME = 60
# After how many seconds an Add that did not end is taken for one that was killed: another window could be adding, and
# NetworkManager still be at it. And how often the VPNs in use are listened to, and how many times something was sent
# then and nothing came back when one is silent.
LEFT, LISTEN, PATIENCE = 60, 5, 3
# A key for X25519 in the form that openssl reads, up to the key itself.
SECRET_KEY = bytes.fromhex("302e020100300506032b656e04220420")
REASONS = {NM.ActiveConnectionStateReason.LOGIN_FAILED: "login", NM.ActiveConnectionStateReason.NO_SECRETS: "secrets",
           NM.ActiveConnectionStateReason.CONNECT_TIMEOUT: "slow",
           NM.ActiveConnectionStateReason.SERVICE_START_FAILED: "service",
           NM.ActiveConnectionStateReason.SERVICE_START_TIMEOUT: "service",
           NM.ActiveConnectionStateReason.DEVICE_DISCONNECTED: "network"}


def say(**what):
    print(json.dumps(what), flush=True)


def public_key(secret):
    """Returns the public key that belongs to a secret one, both as WireGuard writes them."""
    code, answer = run(["/usr/bin/openssl", "pkey", "-inform", "DER", "-pubout", "-outform", "DER"],
                       SECRET_KEY + GLib.base64_decode(secret))
    if code != 0 or len(answer) < 32:
        raise Refused("key")
    return GLib.base64_encode(answer[-32:])


def new_key():
    """Returns a new secret key as WireGuard writes it."""
    code, answer = run(["/usr/bin/openssl", "genpkey", "-algorithm", "X25519", "-outform", "DER"])
    if code != 0 or len(answer) != len(SECRET_KEY) + 32 or not answer.startswith(SECRET_KEY):
        raise Refused("key")
    return GLib.base64_encode(answer[-32:])


def named(text):
    """Returns a name that can be shown, of a text from outside or that was typed."""
    name = " ".join(seen(text).split())[:MOST_NAME].strip()
    if not name:
        raise Refused("name")
    return name


def interface(name, taken):
    """Returns a name for the interface of a WireGuard VPN, made of its own as far as that can be."""
    base = re.sub(r"[^a-z0-9-]", "", name.lower()).strip("-")[:12] or "vpn"
    # The kernel has something else by these names.
    base = f"vpn-{base}" if base in ("all", "default") else base
    return next(one for one in [base, *(f"{base}{number}" for number in range(1, 1000))]
                if one not in taken and not os.path.exists(f"/sys/class/net/{one}"))


def plain(value):
    """Returns a value for the bus in the form that mgem-change takes, with a variant as its type and what is in it."""
    if value.get_type_string() == "v":
        inside = value.get_variant()
        return [inside.get_type_string(), plain(inside)]
    if not value.is_container():
        return value.unpack()
    parts = [value.get_child_value(index) for index in range(value.n_children())]
    if value.get_type_string().startswith("a{"):
        return {part.get_child_value(0).unpack(): plain(part.get_child_value(1)) for part in parts}
    return [plain(part) for part in parts]


def exit_node():
    """Returns whether an exit node of Tailscale takes everything: its table has a way for all addresses then."""
    return any(run(["/usr/sbin/ip", family, "route", "show", "table", "52", "default"])[1] for family in ("-4", "-6"))


class Agent:
    """Answers NetworkManager when it needs a password for a VPN that was connected here, by asking the window."""

    def __init__(self, bus):
        self.bus, self.waiting, self.uuid, self.tries = bus, None, None, {}
        bus.register_object(PATH + "/SecretAgent", Gio.DBusNodeInfo.new_for_xml(AGENT_XML).interfaces[0], self.called,
                            None, None)

    def register(self):
        """Tells NetworkManager that it is there, which it forgets when it starts again. Each window has a name of its
        own, as only one can have the same."""
        self.bus.call(NAME, PATH + "/AgentManager", NAME + ".AgentManager", "RegisterWithCapabilities",
                      GLib.Variant("(su)", (f"org.mgem.vpn.p{os.getpid()}", 1)), None, Gio.DBusCallFlags.NONE, -1, None,
                      lambda bus, result: self.registered(result))

    def registered(self, result):
        with contextlib.suppress(GLib.Error):
            self.bus.call_finish(result)

    def expect(self, uuid):
        """Answers for this VPN from now on, which the person wants to connect."""
        self.uuid = uuid
        self.tries.clear()

    def called(self, bus, sender, _path, _interface, method, given, invocation):
        if bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetNameOwner",
                         GLib.Variant("(s)", (NAME,)), None, Gio.DBusCallFlags.NONE, 5000, None).unpack()[0] != sender:
            invocation.return_dbus_error(AGENT + ".PermissionDenied", "Only NetworkManager may ask")
        elif method != "GetSecrets":
            if method == "CancelGetSecrets":
                self.drop()
            invocation.return_value(None)
        else:
            connection, _, setting, hints, flags = given.unpack()
            self.ask(connection, setting, hints, flags, invocation)

    def ask(self, connection, setting, hints, flags, invocation):
        uuid, data = connection["connection"]["uuid"], connection.get("vpn", {}).get("data", {})
        if setting != "vpn" or uuid != self.uuid or not flags & MAY_ASK:
            invocation.return_dbus_error(AGENT + ".NoSecrets", "There are none here")
            return
        self.drop()
        wanted = [hint for hint in hints if not hint.startswith("x-")]
        # Without a hint it is what the connection says that is not kept.
        secret = (wanted or [name for name in SECRETS if data.get(name + "-flags") == UNKEPT] or SECRETS)[0]
        self.waiting = (invocation, secret)
        say(asked={"uuid": uuid, "secret": secret, "again": self.tries.get(secret, 0) > 0})
        self.tries[secret] = self.tries.get(secret, 0) + 1

    def answer(self, text):
        """Hands on what was typed, or refuses with None."""
        if not self.waiting:
            return
        (invocation, secret), self.waiting = self.waiting, None
        if text is None:
            invocation.return_dbus_error(AGENT + ".UserCanceled", "It was not given")
        else:
            invocation.return_value(GLib.Variant("(a{sa{sv}})", (
                {"vpn": {"secrets": GLib.Variant("a{ss}", {secret: text})}},)))
        say(asked=None)

    def drop(self):
        """Forgets a question that NetworkManager does not wait for any more."""
        if self.waiting:
            self.waiting[0].return_dbus_error(AGENT + ".AgentCanceled", "It is not asked any more")
            self.waiting = None
            say(asked=None)


class Vpns:
    """The VPNs of NetworkManager and what can be done with them."""

    def __init__(self):
        self.client = NM.Client.new(None)
        self.agent = Agent(self.client.get_dbus_connection())
        plugins = NM.VpnPluginInfo.list_load()
        self.openvpn = NM.VpnPluginInfo.list_find_by_service(plugins, laying.OPENVPN)
        self.secret = None
        self.found, self.told, self.exit, self.due, self.looking = None, None, False, 0, 0
        # For each VPN in use the bytes that came and went, and how often only the second had grown.
        self.heard = {}
        self.person = pwd.getpwuid(os.getuid()).pw_name
        self.look_for_exit()
        for signal in ("connection-added", "connection-removed", "active-connection-removed", "notify::nm-running"):
            self.client.connect(signal, self.changed)
        self.client.connect("notify::nm-running", lambda *_: self.agent.register())
        self.client.connect("active-connection-added", self.appeared)
        for connection in self.client.get_connections():
            connection.connect("changed", self.changed)
        self.client.connect("connection-added", lambda _, connection: connection.connect("changed", self.changed))
        for active in self.client.get_active_connections():
            self.appeared(self.client, active)
        self.agent.register()
        if self.client.get_nm_running():
            clear_killed(self.client.get_connections())
        self.tell()

    def appeared(self, _client, active):
        active.connect("state-changed", self.moved)
        # What the server gives is there a little later.
        for what in ("ip4-config", "ip6-config"):
            active.connect(f"notify::{what}", self.configured, what)
            self.configured(active, None, what)

    def configured(self, active, _, what):
        """Follows what a VPN has got from its server for IPv4 or IPv6, which comes bit by bit."""
        if config := active.get_property(what):
            for part in ("addresses", "routes", "nameservers"):
                config.connect(f"notify::{part}", self.changed)
        self.changed()

    def moved(self, active, state, reason):
        """Follows a connection that comes up or goes down."""
        self.changed()
        if state != NM.ActiveConnectionState.DEACTIVATED or active.get_uuid() != self.agent.uuid:
            return
        self.agent.drop()
        if reason != NM.ActiveConnectionStateReason.USER_DISCONNECTED:
            say(failed={"uuid": active.get_uuid(), "reason": REASONS.get(reason, "other")})
        self.agent.uuid = None

    def changed(self, *_):
        """Tells the state soon, once for all that changes together."""
        if not self.due:
            self.due = GLib.timeout_add(50, self.tell)

    def look_for_exit(self):
        self.tailscale = shutil.which("tailscale") is not None
        self.exit = self.tailscale and exit_node()

    def tell(self):
        self.due = 0
        active = {one.get_uuid(): one for one in self.client.get_active_connections()}
        vpns = [self.facts(one, active.get(one.get_uuid())) for one in self.client.get_connections()
                if laying.kind(one)]
        state = {"vpns": vpns, "openvpn": self.openvpn is not None, "running": self.client.get_nm_running(),
                 "tailscale": ("exit" if self.exit else "beside") if self.tailscale else None}
        if state != self.told:
            self.told = state
            say(state=state)
        # Whether a server answers shows only in numbers, which nobody tells of.
        if any(vpn["state"] == "up" for vpn in vpns) and not self.looking:
            self.looking = GLib.timeout_add_seconds(LISTEN, self.listen)
        return False

    def listen(self):
        """Sees whether the VPNs in use have an answer to what they sent."""
        self.looking, before, self.heard = 0, self.heard, {}
        for active in self.client.get_active_connections():
            if laying.kind(active.get_connection()) and (now := self.traffic(active)):
                came, went, missed = before.get(active.get_uuid(), (*now, 0))
                missed = 0 if now[0] != came else missed + (now[1] > went)
                self.heard[active.get_uuid()] = (*now, missed)
        return self.tell()

    def facts(self, connection, active):
        """Returns what is told of a VPN."""
        setting, kind = connection.get_setting_connection(), laying.kind(connection)
        states = {NM.ActiveConnectionState.ACTIVATED: "up", NM.ActiveConnectionState.ACTIVATING: "changing",
                  NM.ActiveConnectionState.DEACTIVATING: "changing"}
        state = states.get(active.get_state(), "down") if active else "down"
        whole, stops = laying.whole(connection), laying.stops(connection)
        facts = {"uuid": connection.get_uuid(), "name": connection.get_id(), "kind": kind, "state": state,
                 "foreign": external(connection),
                 "autoconnect": setting.get_autoconnect(), "everything": any(whole), "carries": whole, "stops": stops,
                 "dns": None, "inside": laying.inside(connection), "login": False, "keep": False, "username": None,
                 "apart": False, "named": False, "silent": state == "up" and self.silent(connection, active)}
        configs = [active.get_ip4_config(), active.get_ip6_config()] if state == "up" else []
        facts["addresses"] = [one.get_address() for config in configs if config for one in config.get_addresses()
                              if not one.get_address().startswith("fe80:")]
        if kind == "wireguard":
            facts["dns"] = any(setting.get_num_dns() for setting, _, _ in laying.families(connection))
            facts["named"] = None in laying.endpoints(connection)
        else:
            facts["carries"] = [None if one and not configs else one and carried(config)
                                for one, config in zip(whole, configs or (None, None))]
            if configs:
                facts["dns"] = any(config and config.get_nameservers() for config in configs)
            facts["apart"] = any(owner(path) != connection.get_uuid() for path in files(connection))
            setting = connection.get_setting_vpn()
            flags = [setting.get_data_item(name + "-flags") for name in SECRETS]
            if kind == "openvpn" and setting.get_data_item("connection-type") in ("password", "password-tls"):
                facts["username"] = setting.get_data_item("username") or ""
            facts |= {"login": any(flags), "keep": any(flags) and all(one in (None, KEPT) for one in flags)}
        return facts

    def silent(self, connection, active):
        """Returns whether the server of a VPN in use does not answer. WireGuard is up without any answer."""
        if self.heard.get(active.get_uuid(), (0, 0, 0))[2] >= PATIENCE:
            return True
        now = self.traffic(active) if laying.kind(connection) == "wireguard" else None
        return bool(now) and now[0] == 0

    def traffic(self, active):
        """Returns the bytes that came and went by the interface of a VPN, or None. NetworkManager names the one below
        for OpenVPN, so it is found by its address."""
        config = active.get_ip4_config() or active.get_ip6_config()
        own = {one.get_address() for one in config.get_addresses()} if config else set()
        for device in self.client.get_devices():
            config = device.get_ip4_config() or device.get_ip6_config()
            if config and own & {one.get_address() for one in config.get_addresses()}:
                with contextlib.suppress(OSError, ValueError):
                    return tuple(int(open_text(f"/sys/class/net/{device.get_iface()}/statistics/{way}_bytes"))
                                 for way in ("rx", "tx"))
        return None

    def find(self, uuid):
        connection = self.client.get_connection_by_uuid(uuid)
        if not connection or not laying.kind(connection):
            raise Refused("gone")
        if external(connection):
            raise Refused("foreign")
        return connection

    def later(self, begin, finish, then, *given, failed=lambda: None):
        """Has NetworkManager do something and answers with what "then" makes of the result, or calls "failed" when
        it refused. Returns nothing to answer yet."""
        number = self.number

        def done(source, result):
            try:
                answer(number, then(getattr(source, finish)(result)))
            except GLib.Error as error:
                # Any other error, such as a late answer or none, leaves open whether it was done.
                if error.domain in REFUSALS:
                    failed()
                answer(number, {"problem": refusal(Gio.DBusError.get_remote_error(error) or "")})
        begin(*given, None, done)

    def apart(self, connection, method, signature, given, then):
        """Calls a method of a connection in a process of its own, which polkit may ask a password for, and answers with
        what "then" makes of the result. Returns nothing to answer yet."""
        number = self.number
        call = {"service": NAME, "path": connection.get_path(), "interface": NAME + ".Settings.Connection",
                "method": method, "signature": signature, "arguments": given, "limit": LOOKING}
        launcher = Gio.SubprocessLauncher.new(Gio.SubprocessFlags.STDOUT_PIPE)
        launcher.setenv("MGEM_CALLS", json.dumps([call]), True)
        launcher.setenv("MGEM_WINDOW", str(os.getpid()), True)

        def done(process, result):
            try:
                told = json.loads(process.communicate_utf8_finish(result)[1] or "{}")
                if "result" in told:
                    answer(number, then(*told["result"]))
                else:
                    answer(number, {"problem": refusal(told.get("error", {}).get("name", ""))})
            except (GLib.Error, KeyError, ValueError):
                answer(number, {"problem": "failed"})
            except Refused as refused:
                answer(number, {"problem": str(refused)})
        launcher.spawnv([CHANGE]).communicate_utf8_async(None, None, done)

    def look(self, path):
        self.found = None
        found = vpnfile.taken(path)
        return self.hold(found, named(os.path.splitext(os.path.basename(path))[0]))

    def key(self, private):
        secret = new_key() if private is None else vpnmake.matched("private", private, vpnmake.KEY)[0]
        public = public_key(secret)
        self.secret = secret
        return {"text": public}

    def make(self, kind, name, given):
        self.found = None
        if kind == "wireguard" and not self.secret:
            raise Refused("key")
        found = vpnmake.wireguard(self.secret, given) if kind == "wireguard" else vpnmake.openvpn(given)
        return self.hold(found, named(name))

    def hold(self, found, name):
        """Keeps what is to be added, once NetworkManager has understood it, and tells what it is."""
        if found.kind == "openvpn" and not self.openvpn:
            raise Refused("plugin")
        connection = self.imported(found, name, None)
        laying.lay(connection, True, True, self.client.get_connections())
        self.found = found
        facts = self.facts(connection, None)
        return {"kind": found.kind, "name": name, "left": found.left,
                "login": found.kind == "openvpn" and "auth-user-pass" in found.lines,
                **{key: facts[key] for key in ("everything", "carries", "stops", "dns")}}

    def imported(self, found, name, uuid):
        """Returns the connection that NetworkManager's import makes of a file. With a uuid the parts that OpenVPN needs
        as files are written, by names that begin with it."""
        paths = {part: os.path.join(PARTS, f"mgem-{uuid}-{part}.pem") for part in found.parts}
        with workplace() as folder:
            if uuid and paths:
                os.makedirs(PARTS, mode=0o700, exist_ok=True)
                save(adding(uuid), open_text("/etc/machine-id").encode(), False)
                for part, path in paths.items():
                    save(path, found.parts[part], False)
            elif paths:
                # Its import looks at a key, to see whether it is locked.
                paths = {part: os.path.join(folder, part) for part in paths}
                for part, path in paths.items():
                    save(path, found.parts[part], False)
            taken = [one.get_interface_name() for one in self.client.get_connections()]
            label = interface(name, taken) if found.kind == "wireguard" else "vpn"
            path = os.path.join(folder, label + (".conf" if found.kind == "wireguard" else ".ovpn"))
            save(path, found.text(paths).encode(), False)
            try:
                if found.kind == "wireguard":
                    connection = NM.conn_wireguard_import(path)
                else:
                    connection = self.openvpn.load_editor_plugin().import_(path)
            except GLib.Error as error:
                # Its words can have a part of the file in them.
                raise Refused("meaning") from error
        setting = connection.get_setting_connection()
        for key, value in (("id", name), ("uuid", uuid or NM.utils_uuid_generate()), ("autoconnect", False),
                           ("type", "wireguard" if found.kind == "wireguard" else "vpn")):
            setting.set_property(key, value)
        connection.normalize()
        return connection

    def add(self, name):
        if not self.found:
            raise Refused("gone")
        found, name, uuid = self.found, named(name), NM.utils_uuid_generate()
        try:
            connection = self.imported(found, name, uuid)
            connection.get_setting_connection().add_permission("user", self.person, None)
            if found.kind == "openvpn":
                self.keep(connection, False)
                if found.username:
                    connection.get_setting_vpn().add_data_item("username", found.username)
            laying.lay(connection, True, True, self.client.get_connections())
        except (GLib.Error, OSError, Refused):
            clear_parts([], uuid)
            raise

        def added(_):
            with contextlib.suppress(FileNotFoundError):
                os.unlink(adding(uuid))
            self.found = self.secret = None
            return {"uuid": uuid}
        self.later(self.client.add_connection2, "add_connection2_finish", added,
                   connection.to_dbus(NM.ConnectionSerializationFlags.ALL), ADD, None, False,
                   failed=lambda: clear_parts([], uuid))

    @staticmethod
    def keep(connection, kept):
        """Has NetworkManager keep the passwords of a VPN, or ask for them each time."""
        setting = connection.get_setting_vpn()
        for name in SECRETS:
            if setting.get_data_item(name + "-flags") is not None:
                setting.add_data_item(name + "-flags", KEPT if kept else UNKEPT)
                if not kept:
                    setting.remove_secret(name)

    def connect(self, uuid):
        connection = self.find(uuid)
        self.agent.expect(uuid)
        self.later(self.client.activate_connection_async, "activate_connection_finish", lambda _: {}, connection,
                   None, None)

    def disconnect(self, uuid):
        active = next((one for one in self.client.get_active_connections() if one.get_uuid() == uuid), None)
        self.agent.drop()
        if not active or not laying.kind(self.find(uuid)):
            return {}
        self.later(self.client.deactivate_connection_async, "deactivate_connection_finish", lambda _: {}, active)
        return None

    def remove(self, uuid):
        def removed():
            clear_parts([one for one in self.client.get_connections() if one.get_uuid() != uuid], uuid)
            return {}
        self.apart(self.find(uuid), "Delete", "", [], removed)

    def change(self, uuid, **wanted):
        remote = self.find(uuid)
        connection = NM.SimpleConnection.new_clone(remote)
        if "autoconnect" in wanted:
            connection.get_setting_connection().set_property("autoconnect", wanted["autoconnect"])
        if "username" in wanted:
            connection.get_setting_vpn().add_data_item("username", vpnfile.username(wanted["username"]))
        if "keep" in wanted:
            self.keep(connection, wanted["keep"])
        if "everything" in wanted or "tailscale" in wanted:
            others = [one for one in self.client.get_connections() if one.get_uuid() != uuid]
            laying.lay(connection, wanted.get("everything", any(laying.whole(remote))),
                       wanted.get("tailscale", laying.inside(remote)), others)
        # NetworkManager keeps the keys and passwords that it is not given.
        settings = connection.to_dbus(NM.ConnectionSerializationFlags.WITH_NON_SECRET)
        self.apart(remote, "Update2", "a{sa{sv}}ua{sv}", [plain(settings), TO_DISK, {}], lambda _: {})

    def public(self, uuid):
        def got(secrets):
            return {"text": public_key(secrets["wireguard"]["private-key"])}
        connection = self.find(uuid)
        if laying.kind(connection) != "wireguard":
            raise Refused("gone")
        self.apart(connection, "GetSecrets", "s", ["wireguard"], got)

    def answer(self, text):
        self.agent.answer(text)
        return {}

    def exit_again(self):
        self.look_for_exit()
        self.changed()
        return {}


def open_text(path):
    """Returns the text of a small file."""
    with open(path) as file:
        return file.read()


def external(connection):
    """Returns whether another program made a connection, which NetworkManager only shows."""
    return isinstance(connection, NM.RemoteConnection) and bool(
        connection.get_flags() & NM.SettingsConnectionFlags.EXTERNAL)


def carried(config):
    """Returns whether what a server gave for IPv4 or IPv6 has a way for all addresses, which can come in pieces. For
    IPv6 it is enough to have 2000::/3, where all of the internet is."""
    ways = {4: [], 6: []}
    for route in config.get_routes() if config else ():
        way = ipaddress.ip_network(f"{route.get_dest()}/{route.get_prefix()}")
        ways[way.version].append(way)
    return any(way.prefixlen == 0 for way in ipaddress.collapse_addresses(ways[4])) or any(
        way.supernet_of(ipaddress.ip_network("2000::/3")) for way in ipaddress.collapse_addresses(ways[6]))


def files(connection):
    """Returns the paths of the files that a VPN uses, without the links in them. WireGuard has none."""
    setting = connection.get_setting_vpn()
    values = [setting.get_data_item(key) or "" for key in setting.get_data_keys() or []] if setting else []
    return [os.path.realpath(value) for value in values if value.startswith("/")]


def owner(path):
    """Returns the uuid of the VPN that a file was written for here, or None for another file. The path has no links."""
    folder, name = os.path.split(path)
    ours = OUR_PART.fullmatch(name)
    return ours[1] if ours and folder == os.path.realpath(PARTS) else None


def adding(uuid):
    """Returns the path of the mark that is there while a VPN is added."""
    return os.path.join(PARTS, f"mgem-{uuid}.adding")


def clear_parts(connections, uuid):
    """Deletes the files with keys that were written here for a VPN that is removed or did not come to be. What one of
    the connections uses stays, as for a copy."""
    used = {path for connection in connections for path in files(connection)}
    for path in glob.glob(os.path.join(glob.escape(PARTS), f"mgem-{uuid}-*.pem")):
        with contextlib.suppress(OSError):
            if os.path.realpath(path) not in used:
                os.unlink(path)
    # Last, so that the rest is found again if this is ended.
    with contextlib.suppress(OSError):
        os.unlink(adding(uuid))


def clear_killed(connections):
    """Deletes what is left of VPNs that were being added when the window was killed. Only the mark tells that: a file
    of a VPN that is not known here can belong to another system that has the same home."""
    known, here = {one.get_uuid() for one in connections}, open_text("/etc/machine-id")
    for path in glob.glob(os.path.join(glob.escape(PARTS), "mgem-*.adding")):
        with contextlib.suppress(OSError):
            mark = ADDING.fullmatch(os.path.basename(path))
            if not mark or time.time() - os.stat(path).st_mtime < LEFT or open_text(path) != here:
                continue
            if mark[1] in known:
                os.unlink(path)
            else:
                clear_parts(connections, mark[1])


# The errors by which NetworkManager itself says no.
REFUSALS = {GLib.quark_to_string(kind.quark()) for kind in (NM.SettingsError, NM.ConnectionError)}


def refusal(name):
    """Returns the word for an error of NetworkManager, by its name. What it says goes nowhere: that can have what was
    typed in it."""
    return "denied" if name.endswith(("PermissionDenied", "NotAuthorized")) else "failed"


def answer(number, result):
    say(id=number, **result)


def heard(vpns, line):
    """Does what a line asks for. What takes time is answered later."""
    asked = json.loads(line)
    vpns.number, what = asked.pop("id"), asked.pop("do")
    actions = {"look": vpns.look, "key": vpns.key, "make": vpns.make, "add": vpns.add, "connect": vpns.connect,
               "disconnect": vpns.disconnect, "remove": vpns.remove, "change": vpns.change, "public": vpns.public,
               "answer": vpns.answer, "exit": vpns.exit_again}
    try:
        result = actions[what](**asked)
    except Refused as refused:
        result = {"problem": str(refused), **refused.more}
    except (GLib.Error, OSError):
        result = {"problem": "failed"}
    except Exception as error:
        # A mistake here. Where it is may be told, but not its words, which can have a key in them.
        print(type(error).__name__, *traceback.format_tb(error.__traceback__), file=sys.stderr)
        result = {"problem": "failed"}
    if result is not None:
        answer(vpns.number, result)


def main():
    # What is typed must not end up in what a crash leaves on the disk, and other programs of the person may not look
    # for it here.
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    ctypes.CDLL(None).prctl(PR_SET_DUMPABLE, 0, 0, 0, 0)
    os.umask(0o077)
    clear()
    loop, rest = GLib.MainLoop(), bytearray()
    try:
        vpns = Vpns()
    except GLib.Error:
        say(state=None)
        return

    def readable(source, _condition):
        data = source.read(65536)
        if not data:
            loop.quit()
            return False
        *lines, left = (rest + data).split(b"\n")
        rest[:] = left
        for line in lines:
            heard(vpns, line)
        return True

    GLib.io_add_watch(open(0, "rb", buffering=0), GLib.PRIORITY_DEFAULT, GLib.IOCondition.IN | GLib.IOCondition.HUP,
                      readable)
    loop.run()


if __name__ == "__main__":
    main()
