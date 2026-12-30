#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the program that pairs with a Bluetooth device, against a BlueZ that is made up and
a bus of its own: pairing.py PROGRAM [ARGUMENT ...]. Run in a container."""
import json
import os
import select
import socket
import struct
import subprocess
import sys
import tempfile
import time

from gi.repository import Gio, GLib

DEVICE = "/org/bluez/hci0/dev_AA_00_00_00_00_01"
OTHER = "/org/bluez/hci0/dev_AA_00_00_00_00_02"
AGENT = "/org/mgem/pairing"
XML = """<node><interface name="org.bluez.AgentManager1"><method name="RegisterAgent">
<arg type="o" direction="in"/><arg type="s" direction="in"/></method></interface>
<interface name="org.bluez.Device1"><method name="Pair"/></interface></node>"""
CONFIG = """<busconfig><type>system</type><listen>unix:path={}</listen><auth>EXTERNAL</auth>
<policy context="default"><allow user="*"/><allow own="*"/><allow send_type="method_call"/>
<allow send_destination="*"/><allow receive_sender="*"/>
<allow send_type="signal" send_requested_reply="false"/><allow receive_type="signal" receive_requested_reply="false"/>
<allow send_type="method_return" send_requested_reply="false"/><allow send_type="error" send_requested_reply="false"/>
<allow receive_type="method_return" receive_requested_reply="false"/>
<allow receive_type="error" receive_requested_reply="false"/></policy></busconfig>"""
FLAGS = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
REJECTED = "org.bluez.Error.Rejected"

failed = 0


def check(what, found, expected):
    global failed
    if found == expected:
        print(f"PASS {what}")
    else:
        failed = 1
        print(f"FAIL {what}: {found!r}, not {expected!r}")


def until(done, seconds=3.0):
    """Serves the bus until done() is true, for so long at most."""
    end = time.monotonic() + seconds
    while not done():
        if time.monotonic() > end:
            return False
        if not GLib.MainContext.default().iteration(False):
            time.sleep(0.002)
    return True


def message(kind, fields, body=b""):
    """Returns a message as it goes over the bus, with whatever fields it is given."""
    def aligned(data, to):
        return data + bytes(-len(data) % to)

    header = b""
    for code, signature, value in fields:
        header = aligned(header, 8) + bytes((code, len(signature))) + signature.encode() + b"\0"
        if signature == "u":
            header = aligned(header, 4) + struct.pack("<I", value)
        elif signature == "g":
            header += bytes((len(value),)) + value.encode() + b"\0"
        else:
            header = aligned(header, 4) + struct.pack("<I", len(value)) + value.encode() + b"\0"
    start = struct.pack("<cBBBIII", b"l", kind, 0, 1, len(body), 2, len(header))
    return aligned(start + header, 8) + body


class Stranger:
    """Another program on the bus, which writes what no library would."""

    CALL, RETURN, ERROR, SIGNAL = 1, 2, 3, 4

    def __init__(self, bus_address):
        self.socket = socket.socket(socket.AF_UNIX)
        self.socket.connect(bus_address.split("path=")[1].split(",")[0])
        self.socket.sendall(b"\0AUTH EXTERNAL " + str(os.getuid()).encode().hex().encode() + b"\r\n")
        self.socket.recv(100)
        self.socket.sendall(b"BEGIN\r\n" + message(self.CALL, [
            (1, "o", "/org/freedesktop/DBus"), (2, "s", "org.freedesktop.DBus"), (3, "s", "Hello"),
            (6, "s", "org.freedesktop.DBus")]))
        self.socket.recv(4096)

    def send(self, to, kind=SIGNAL, fields=(), path="/a", body=b""):
        usual = [(1, "o", path), (2, "s", "org.example.Odd"), (3, "s", "Odd"), (6, "s", to)]
        self.socket.sendall(message(kind, usual + list(fields), body))


class Run:
    """One run of the program, with a BlueZ that it registers with and asks to be paired."""

    def __init__(self, bus_address, program, register=True):
        """register is True to take the agent, False to refuse it and None to wait."""
        self.said, self.rest, self.registered, self.pairing = [], b"", None, None
        self.bus = Gio.DBusConnection.new_for_address_sync(bus_address, FLAGS)
        interfaces = {one.name: one for one in Gio.DBusNodeInfo.new_for_xml(XML).interfaces}
        self.register = register
        self.bus.register_object("/org/bluez", interfaces["org.bluez.AgentManager1"], self.called, None, None)
        self.bus.register_object(DEVICE, interfaces["org.bluez.Device1"], self.called, None, None)
        self.owned = False
        self.name = Gio.bus_own_name_on_connection(self.bus, "org.bluez", Gio.BusNameOwnerFlags.NONE,
                                                   lambda *_: setattr(self, "owned", True), None)
        until(lambda: self.owned)
        self.process = subprocess.Popen(program + [DEVICE], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        stderr=subprocess.PIPE, env=dict(os.environ, DBUS_SYSTEM_BUS_ADDRESS=bus_address))
        if register:
            until(lambda: self.pairing is not None)
        elif register is None:
            until(lambda: self.registered is not None)

    def called(self, _bus, sender, _path, _interface, method, given, invocation):
        if method == "RegisterAgent":
            self.registered = (sender, given.unpack())
            if self.register is None:
                self.registering = invocation
            elif self.register:
                invocation.return_value(None)
            else:
                invocation.return_dbus_error("org.bluez.Error.AlreadyExists", "Already Exists")
        else:
            self.pairing = invocation

    def ask(self, method, signature="", values=(), path=AGENT, bus=None):
        """Calls the agent and returns where its answer will be."""
        answer = []

        def done(source, result):
            try:
                answer.append(source.call_finish(result).unpack())
            except GLib.Error as error:
                answer.append(Gio.DBusError.get_remote_error(error))
        (bus or self.bus).call(self.registered[0], path, "org.bluez.Agent1", method,
                               GLib.Variant(f"({signature})", values) if signature else None,
                               None, Gio.DBusCallFlags.NONE, 10000, None, done)
        return answer

    def got(self, answer, seconds=3.0):
        until(lambda: answer, seconds)
        return answer[0] if answer else "no answer"

    def hear(self):
        """Returns the next line that the program writes, as (id, kind, code)."""
        def line():
            if b"\n" not in self.rest and select.select([self.process.stdout], [], [], 0)[0]:
                self.rest += os.read(self.process.stdout.fileno(), 1 << 20)
            return b"\n" in self.rest
        if not until(line):
            return None
        first, self.rest = self.rest.split(b"\n", 1)
        said = json.loads(first)
        return said["id"], said["kind"], said["code"]

    def tell(self, line):
        self.process.stdin.write(line + b"\n")
        self.process.stdin.flush()

    def paired(self, success):
        if success:
            self.pairing.return_value(None)
        else:
            self.pairing.return_dbus_error("org.bluez.Error.AuthenticationFailed", "Authentication Failed")

    def code(self):
        """Returns what the program ended with, or None when it has not."""
        until(lambda: self.process.poll() is not None)
        return self.process.poll()

    def end(self):
        if self.process.poll() is None:
            self.process.kill()
            self.process.wait()
        for pipe in (self.process.stdin, self.process.stdout, self.process.stderr):
            pipe.close()
        Gio.bus_unown_name(self.name)
        if not self.bus.is_closed():
            self.bus.close_sync(None)


def words(run):
    check("it registers as an agent with a screen and keys", run.registered[1], (AGENT, "KeyboardDisplay"))
    answer = run.ask("RequestConfirmation", "ou", (DEVICE, 4321))
    check("a number is shown with six figures", run.hear(), (1, "confirm", "004321"))
    run.tell(b"0 yes")
    run.tell(b"2 yes")
    check("an answer to another question does not count", run.got(answer, 0.3), "no answer")
    run.tell(b"1 yes")
    check("yes accepts the number", run.got(answer), ())
    run.paired(True)
    check("it ends with 0 when paired", run.code(), 0)


def refusals(run):
    answer = run.ask("RequestConfirmation", "ou", (DEVICE, 1))
    run.hear()
    run.tell(b"1 no")
    check("no refuses the number", run.got(answer), REJECTED)
    check("another device is refused", run.got(run.ask("RequestConfirmation", "ou", (OTHER, 1))), REJECTED)
    check("an authorisation is refused", run.got(run.ask("RequestAuthorization", "o", (DEVICE,))), REJECTED)
    check("a service is refused", run.got(run.ask("AuthorizeService", "os", (DEVICE, "0000110b"))), REJECTED)
    check("wrong arguments are refused", run.got(run.ask("RequestConfirmation", "s", ("yes",))),
          "org.freedesktop.DBus.Error.InvalidArgs")
    check("an unknown method is refused", run.got(run.ask("Trust", "o", (DEVICE,))),
          "org.freedesktop.DBus.Error.UnknownMethod")
    check("another object is not there", run.got(run.ask("RequestPinCode", "o", (DEVICE,), path="/org/mgem"))
          .startswith("org.freedesktop.DBus.Error.Unknown"), True)
    run.paired(False)
    check("it ends with 1 when not paired", run.code(), 1)
    check("and says why", b"Authentication Failed" in run.process.stderr.read(), True)


def codes(run):
    answer = run.ask("RequestPinCode", "o", (DEVICE,))
    check("a PIN is asked for", run.hear(), (1, "pin", ""))
    run.tell(b"1 0000")
    check("and given", run.got(answer), ("0000",))
    answer = run.ask("RequestPasskey", "o", (DEVICE,))
    check("a passkey is asked for", run.hear(), (2, "passkey", ""))
    run.tell(b"2 123456")
    check("and given as a number", run.got(answer), (123456,))
    answer = run.ask("RequestPasskey", "o", (DEVICE,))
    run.hear()
    run.tell(b"3 12a")
    check("what is no number is refused", run.got(answer), REJECTED)
    check("a passkey to type is shown", run.got(run.ask("DisplayPasskey", "ouq", (DEVICE, 1234, 0))), ())
    check("with six figures", run.hear(), (4, "show", "001234"))
    odd = '1"}\n{"id": 9, "kind": "confirm"}\u202e'
    check("a PIN to type is shown", run.got(run.ask("DisplayPinCode", "os", (DEVICE, odd))), ())
    check("as it is, on one line", run.hear(), (5, "show", odd))
    check("a cancel is taken", run.got(run.ask("Cancel")), ())
    check("and said", run.hear(), (6, "none", ""))


def strangers(run):
    stranger = Gio.DBusConnection.new_for_address_sync(os.environ["ADDRESS"], FLAGS)
    answer = run.ask("RequestConfirmation", "ou", (DEVICE, 1))
    run.hear()
    check("one who is not BlueZ cannot cancel", run.got(run.ask("Cancel", bus=stranger)), REJECTED)
    check("nor ask", run.got(run.ask("RequestPinCode", "o", (DEVICE,), bus=stranger)), REJECTED)
    run.tell(b"1 yes")
    check("and BlueZ's question still stands", run.got(answer), ())
    stranger.close_sync(None)


def accepted(run):
    """Whether the program still asks, takes the answer and ends as it should."""
    answer = run.ask("RequestConfirmation", "ou", (DEVICE, 1))
    said = run.hear()
    if said is None:
        return False
    run.tell(f"{said[0]} yes".encode())
    given = run.got(answer)
    run.paired(True)
    return given == () and run.code() == 0


def signals(run):
    stranger, to = Stranger(os.environ["ADDRESS"]), run.registered[0]
    for what, odd in (("an unknown field", {"fields": [(100, "s", "x")]}), ("another", {"fields": [(200, "u", 1)]}),
                      ("2 MiB of body", {"fields": [(8, "g", "ay")], "body": struct.pack("<I", 2 << 20) + bytes(2 << 20)}),
                      ("a path of 70 kB", {"path": "/" + "a" * 70000})):
        stranger.send(to, **odd)
        time.sleep(0.2)
        check(f"a signal with {what} does not end it", run.process.poll(), None)
    check("and pairing goes on", accepted(run), True)


def claimed_answers(run):
    stranger, to = Stranger(os.environ["ADDRESS"]), run.registered[0]
    for serial in range(1, 9):
        stranger.send(to, fields=[(5, "u", serial)])
    until(lambda: run.process.poll() is not None, 0.3)
    check("a signal that claims to answer is not the answer", run.process.poll(), None)
    run.registering.return_value(None)
    until(lambda: run.pairing is not None)
    for serial in range(1, 9):
        stranger.send(to, kind=Stranger.RETURN, fields=[(5, "u", serial)])
    until(lambda: run.process.poll() is not None, 0.3)
    check("nor is a stranger's return", run.process.poll(), None)
    check("and pairing goes on", run.pairing is not None and accepted(run), True)


def two_questions(run):
    first = run.ask("RequestConfirmation", "ou", (DEVICE, 1))
    run.hear()
    run.ask("RequestPinCode", "o", (DEVICE,))
    check("a new question refuses the one before it", run.got(first), REJECTED)


def not_read(run):
    for _ in range(5):
        answer = run.ask("DisplayPinCode", "os", (DEVICE, "9" * 100000))
        if run.got(answer) != ():
            break
    check("a window that does not read blocks nothing", answer, [()])
    run.process.stdin.close()
    check("and can still give up", run.code(), 1)


def no_words(run):
    reply = Gio.DBusMessage.new_method_reply(run.pairing.get_message())
    reply.set_message_type(Gio.DBusMessageType.ERROR)
    reply.set_error_name("org.bluez.Error.Failed")
    run.bus.send_message(reply, Gio.DBusSendMessageFlags.NONE)
    check("an error without a text is an error", run.code(), 1)


def gone(run):
    run.bus.close_sync(None)
    check("it ends when BlueZ goes away", run.code(), 1)


def given_up(run):
    run.ask("RequestConfirmation", "ou", (DEVICE, 1))
    run.hear()
    run.process.stdin.close()
    check("it gives up when its input is closed", run.code(), 1)


with tempfile.TemporaryDirectory() as folder:
    with open(f"{folder}/bus.conf", "w") as file:
        file.write(CONFIG.format(f"{folder}/bus"))
    daemon = subprocess.Popen(["dbus-daemon", f"--config-file={folder}/bus.conf", "--nofork", "--print-address"],
                              stdout=subprocess.PIPE)
    address = os.environ["ADDRESS"] = daemon.stdout.readline().decode().strip()
    try:
        for scenario in (words, refusals, codes, strangers, signals, claimed_answers, two_questions, not_read,
                         no_words, gone, given_up):
            run = Run(address, sys.argv[1:], register=None if scenario is claimed_answers else True)
            scenario(run)
            run.end()
        run = Run(address, sys.argv[1:], register=False)
        check("it ends with 1 when BlueZ does not take it", run.code(), 1)
        run.end()
        alone = subprocess.run(sys.argv[1:] + [DEVICE], stdin=subprocess.PIPE, capture_output=True, timeout=10,
                               env=dict(os.environ, DBUS_SYSTEM_BUS_ADDRESS=address))
        check("it ends with 1 when there is no BlueZ", alone.returncode, 1)
        run = Run(address, sys.argv[1:])
        daemon.terminate()
        daemon.wait()
        check("it ends when the bus goes away", run.code() is not None, True)
        run.end()
    finally:
        if daemon.poll() is None:
            daemon.terminate()
            daemon.wait()
sys.exit(failed)
