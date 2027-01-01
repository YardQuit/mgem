#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the program that asks for passwords for polkit, against a polkit, a helper of polkit's, a login and
a fingerprint reader that are made up, on a bus of their own: polkit_agent.py PROGRAM [ARGUMENT ...].
It runs as the root of a container that is thrown away, and the program as the person "dev" there."""
import fcntl
import json
import os
import pwd
import signal
import socket
import subprocess
import sys
import tempfile
import time

from gi.repository import Gio, GLib

POLKIT = "org.freedesktop.PolicyKit1"
AGENT = "/org/mgem/PolicyKit1/AuthenticationAgent"
CANCELLED = f"{POLKIT}.Error.Cancelled"
SOCKET = "/run/polkit/agent-helper.socket"
PROGRAM = "/usr/lib/polkit-1/polkit-agent-helper-1"
RELAY = "/run/made-up-helper"
PASSWORD = "öppna \"sesam\" \\ 7"
ASKS = "PAM_PROMPT_ECHO_OFF Password: "
XML = f"""<node>
<interface name="{POLKIT}.Authority"><method name="RegisterAuthenticationAgent"><arg type="(sa{{sv}})" direction="in"/>
<arg type="s" direction="in"/><arg type="s" direction="in"/></method>
<property name="BackendName" type="s" access="read"/><property name="BackendVersion" type="s" access="read"/>
<property name="BackendFeatures" type="u" access="read"/><signal name="Changed"/></interface>
<interface name="org.freedesktop.login1.Session"><property name="Id" type="s" access="read"/></interface>
<interface name="net.reactivated.Fprint.Manager"><method name="GetDefaultDevice"><arg type="o" direction="out"/></method></interface>
<interface name="net.reactivated.Fprint.Device">
<method name="ListEnrolledFingers"><arg type="s" direction="in"/><arg type="as" direction="out"/></method>
<method name="Claim"><arg type="s" direction="in"/></method><method name="Release"/></interface></node>"""
CONFIG = """<busconfig><type>system</type><listen>unix:path={}</listen><auth>EXTERNAL</auth>
<policy context="default"><allow user="*"/><allow own="*"/><allow send_type="method_call"/>
<allow send_destination="*"/><allow receive_sender="*"/>
<allow send_type="signal" send_requested_reply="false"/><allow receive_type="signal" receive_requested_reply="false"/>
<allow send_type="method_return" send_requested_reply="false"/><allow send_type="error" send_requested_reply="false"/>
<allow receive_type="method_return" receive_requested_reply="false"/>
<allow receive_type="error" receive_requested_reply="false"/></policy></busconfig>"""
# In the place of polkit's program: it hands what it was started with and all that it hears to the test.
RELAYING = f"""#!/usr/bin/python3 -I
import json, os, select, socket, sys
test = socket.socket(socket.AF_UNIX)
test.connect("{RELAY}")
test.sendall((json.dumps([os.getpid(), sys.argv[1:], dict(os.environ)]) + "\\n").encode())
while True:
    for source in select.select([0, test], [], [])[0]:
        data = os.read(0, 65536) if source == 0 else test.recv(65536)
        if not data:
            sys.exit()
        test.sendall(data) if source == 0 else os.write(1, data)
"""
FLAGS = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
DEV = pwd.getpwnam("dev")
interfaces = {one.name: one for one in Gio.DBusNodeInfo.new_for_xml(XML).interfaces}
failed = 0


def check(what, found, expected=True):
    global failed
    if found == expected:
        print(f"PASS {what}", flush=True)
    else:
        failed = 1
        print(f"FAIL {what}: {found!r}, not {expected!r}", flush=True)


def until(done, seconds=4.0):
    """Serves the bus until done() is true, for so long at most."""
    end = time.monotonic() + seconds
    while not done():
        if time.monotonic() > end:
            return False
        GLib.MainContext.default().iteration(False) or time.sleep(0.005)
    return True


def rest(seconds):
    until(lambda: False, seconds)


def name_of(who):
    return who.pw_gecos.split(",")[0] or who.pw_name


class Conversation:
    """One check, seen from polkit's helper."""

    def __init__(self, connection, relayed):
        connection.setblocking(False)
        self.connection, self.data, self.closed = connection, b"", False
        self.process = self.arguments = self.environment = None
        if relayed:
            self.process, self.arguments, self.environment = json.loads(self.hear())
        else:
            self.account = self.hear()
        self.cookie = self.hear()

    def pull(self):
        try:
            data = self.connection.recv(65536)
            self.data += data
            self.closed = self.closed or not data
        except BlockingIOError:
            pass
        except ConnectionError:
            self.closed = True

    def hear(self, seconds=4.0):
        """Returns the next line that the agent writes, or None."""
        def whole():
            self.pull()
            return b"\n" in self.data or self.closed
        until(whole, seconds)
        if b"\n" not in self.data:
            return None
        line, self.data = self.data.split(b"\n", 1)
        return line.decode()

    def left(self, seconds=4.0):
        """Whether the agent has let go of it."""
        def gone():
            self.pull()
            return self.closed
        return until(gone, seconds)

    def say(self, line):
        self.connection.sendall(line if isinstance(line, bytes) else line.encode() + b"\n")

    def close(self):
        self.connection.close()


class World:
    """One run of the program and all that it speaks with."""

    def __init__(self, address, program, fingers=(), sockets=(SOCKET, RELAY), refusals=0):
        self.address, self.fingers, self.refusals = address, fingers, refusals
        self.taken, self.claims, self.releases = False, 0, 0
        self.registered, self.states, self.output, self.errors, self.servers = [], [], b"", b"", []
        self.others = []
        for path in (SOCKET, RELAY):
            if os.path.exists(path):
                os.unlink(path)
        for path in sockets:
            server = socket.socket(socket.AF_UNIX)
            server.bind(path)
            os.chmod(path, 0o666)
            server.listen()
            server.setblocking(False)
            self.servers.append((server, path == RELAY))
        self.runtime = tempfile.mkdtemp()
        os.chown(self.runtime, DEV.pw_uid, DEV.pw_gid)
        self.polkit = self.join(POLKIT, [("/org/freedesktop/PolicyKit1/Authority", f"{POLKIT}.Authority")])
        self.others.append(self.join("org.freedesktop.login1", [("/org/freedesktop/login1/session/auto", "org.freedesktop.login1.Session")]))
        self.others.append(self.join("net.reactivated.Fprint", [
            ("/net/reactivated/Fprint/Manager", "net.reactivated.Fprint.Manager"),
            ("/net/reactivated/Fprint/Device/0", "net.reactivated.Fprint.Device")]))
        environment = {"DBUS_SYSTEM_BUS_ADDRESS": address, "XDG_RUNTIME_DIR": self.runtime, "LD_PRELOAD": "/tmp/login.so",
                       "LANG": "sv_SE.UTF-8", "PATH": "/usr/bin", "HOME": DEV.pw_dir, "GOTRACEBACK": "none"}
        self.process = subprocess.Popen(program, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                        env=environment, user=DEV.pw_uid, group=DEV.pw_gid, extra_groups=[], cwd="/")
        for pipe in (self.process.stdout, self.process.stderr):
            os.set_blocking(pipe.fileno(), False)
        until(lambda: len(self.registered) > refusals, 10)

    def join(self, name, objects):
        """Returns a program on the bus with this name and these objects."""
        bus = Gio.DBusConnection.new_for_address_sync(self.address, FLAGS)
        values = {"BackendName": GLib.Variant("s", "test"), "BackendVersion": GLib.Variant("s", "1"),
                  "BackendFeatures": GLib.Variant("u", 0), "Id": GLib.Variant("s", "1")}
        for path, interface in objects:
            bus.register_object(path, interfaces[interface], self.called, lambda *given: values[given[4]], None)
        owned = []
        Gio.bus_own_name_on_connection(bus, name, Gio.BusNameOwnerFlags.NONE, lambda *_: owned.append(True), None)
        until(lambda: owned)
        return bus

    def called(self, _bus, sender, _path, _interface, method, given, invocation):
        if method == "RegisterAuthenticationAgent":
            self.registered.append((sender, given.unpack()))
            if len(self.registered) <= self.refusals:
                invocation.return_dbus_error(f"{POLKIT}.Error.Failed", "There is one already")
                return
        self.claims += method == "Claim"
        self.releases += method == "Release"
        if method == "Claim" and self.taken:
            invocation.return_dbus_error("net.reactivated.Fprint.Error.AlreadyInUse", "Taken")
            return
        invocation.return_value({"GetDefaultDevice": GLib.Variant("(o)", ("/net/reactivated/Fprint/Device/0",)),
                                 "ListEnrolledFingers": GLib.Variant("(as)", (list(self.fingers),))}.get(method))

    def call(self, method, signature, values, bus=None, path=AGENT):
        """Calls the agent and returns where its answer will be."""
        answer = []

        def done(source, result):
            try:
                answer.append(source.call_finish(result).unpack())
            except GLib.Error as error:
                answer.append(Gio.DBusError.get_remote_error(error) or "no answer")
        (bus or self.polkit).call(self.registered[-1][0], path, f"{POLKIT}.AuthenticationAgent", method,
                                  GLib.Variant(signature, values), None, Gio.DBusCallFlags.NONE, 60000, None, done)
        return answer

    def begin(self, message="Set the clock", cookie="cookie", people=(1000, 0), kind="unix-user", bus=None, details=None):
        identities = [(kind, {"uid" if kind == "unix-user" else "gid": GLib.Variant("u", one)}) for one in people]
        return self.call("BeginAuthentication", "(sssa{ss}sa(sa{sv}))",
                         ("org.mgem.test", message, "", details or {"a": "b"}, cookie, identities), bus)

    def got(self, answer, seconds=4.0):
        until(lambda: answer, seconds)
        return answer[0] if answer else "nothing"

    def pull(self):
        for pipe, name in ((self.process.stdout, "output"), (self.process.stderr, "errors")):
            data = pipe.read()
            if data:
                setattr(self, name, getattr(self, name) + data)
        lines = self.output.split(b"\n")[:-1]
        self.states += [json.loads(line) for line in lines[len(self.states):]]

    def state(self, test, seconds=4.0):
        """Returns what the agent shows once test is true of it, or None."""
        def right():
            self.pull()
            return bool(self.states) and test(self.states[-1])
        return self.states[-1] if until(right, seconds) else None

    def tell(self, *lines, **what):
        """Writes these lines, or one about the request that is shown."""
        if what:
            lines = [json.dumps({"id": self.states[-1]["id"]} | what).encode()]
        self.process.stdin.write(b"".join(line + b"\n" for line in lines))
        self.process.stdin.flush()

    def conversation(self, seconds=4.0):
        """Returns the next check that the agent begins, or None."""
        for_us = []

        def begun():
            for server, relayed in self.servers:
                try:
                    for_us.append((server.accept()[0], relayed))
                except BlockingIOError:
                    pass
            return for_us
        return Conversation(*for_us[0]) if until(begun, seconds) else None

    def asked(self, **what):
        """Begins a request and returns where its answer will be, once it is shown."""
        self.pull()
        before = max((state["id"] for state in self.states), default=0)
        answer = self.begin(**what)
        self.state(lambda state: state["id"] > before)
        return answer

    def places(self, *words):
        """Returns how often these are in the memory of the agent."""
        process, found = f"/proc/{self.process.pid}", 0
        with open(f"{process}/maps") as maps, open(f"{process}/mem", "rb", 0) as whole:
            for line in maps:
                start, end = (int(one, 16) for one in line.split()[0].split("-"))
                if line.split()[1][0] != "r" or "[v" in line:
                    continue
                whole.seek(start)
                try:
                    data = whole.read(end - start)
                except OSError:
                    continue
                found += sum(data.count(word) for word in words)
        return found

    def works(self):
        """Whether a request can still be answered with the password."""
        answer = self.asked(cookie="still")
        self.tell(answer=PASSWORD, question="")
        one = self.conversation()
        if not one:
            return False
        one.say(ASKS)
        heard = one.hear()
        one.say("SUCCESS")
        return heard == PASSWORD and self.got(answer) == ()

    def code(self):
        until(lambda: self.process.poll() is not None)
        return self.process.poll()

    def end(self):
        if self.process.poll() is None:
            self.process.kill()
            self.process.wait()
        self.pull()
        check("  and what was typed is in nothing that it wrote",
              any(secret.encode() in self.output + self.errors for secret in (PASSWORD, "sesam", "hemlig")), False)
        for pipe in (self.process.stdin, self.process.stdout, self.process.stderr):
            try:
                pipe.close()
            except BrokenPipeError:
                pass
        for server, _ in self.servers:
            server.close()
        for bus in (self.polkit, *self.others):
            if not bus.is_closed():
                bus.close_sync(None)
        subprocess.run(["rm", "-r", self.runtime], check=True)


def usual(world):
    check("it reports for its login, with the language and its object", world.registered[0][1],
          (("unix-session", {"session-id": "1"}), "sv_SE.UTF-8", AGENT))
    answer = world.begin()
    check("what is asked is shown", world.state(lambda state: state["id"]), {
        "id": 1, "message": "Set the clock", "action": "org.mgem.test",
        "people": [name_of(DEV), name_of(pwd.getpwuid(0))], "person": 0, "question": "", "secret": True,
        "checking": False, "finger": False, "trouble": "", "said": ""})
    check("no check begins before the password", world.conversation(1.0), None)
    world.tell(answer="hemlig fel", question="")
    one = world.conversation()
    check("then one does, for the person and the request", (one.account, one.cookie), ("dev", "cookie"))
    check("and it says so", world.state(lambda state: state["checking"]) is not None)
    check("but gives no password before it is asked for", one.hear(0.3), None)
    one.say(ASKS)
    check("then it does", one.hear(), "hemlig fel")
    one.say("FAILURE")
    state = world.state(lambda state: state["trouble"])
    check("a wrong one is told of", (state["trouble"], state["checking"]), ("password", False))
    check("and that check is over", one.left())
    check("polkit has no answer yet", world.got(answer, 0.2), "nothing")
    world.tell(answer=PASSWORD, question="")
    one = world.conversation()
    check("nothing is said of the wrong one any longer", world.state(lambda state: state["checking"])["trouble"], "")
    one.say(ASKS)
    check("letters and signs arrive as they are", one.hear(), PASSWORD)
    one.say("SUCCESS")
    check("polkit is told of the right one", world.got(answer), ())
    check("and nothing is shown", world.state(lambda state: not state["id"]), {"id": 0})
    answer = world.asked()
    world.tell(answer="", question="")
    one = world.conversation()
    one.say(ASKS)
    check("an empty password is passed on as one", one.hear(), "")
    world.tell(refuse=True)
    check("a refusal is one", world.got(answer), CANCELLED)
    check("and ends the check", one.left())
    world.process.stdin.close()
    check("it ends with its input", world.code(), 0)


def questions(world):
    answer = world.asked()
    world.tell(answer=PASSWORD, question="")
    one = world.conversation()
    one.say("PAM_TEXT_INFO Kontot \\303\\245 \\\"dev\\\"\\n l\\\\st")
    check("what else is said is shown, as it was before it was written with signs",
          world.state(lambda state: state["said"])["said"], "Kontot å \"dev\"\n l\\st")
    one.say("PAM_ERROR_MSG Locked for 10 minutes")
    check("so is an error", world.state(lambda state: state["said"].startswith("Locked")) is not None)
    one.say("PAM_PROMPT_ECHO_OFF Please enter the PIN: ")
    state = world.state(lambda state: state["question"])
    check("another question is shown", (state["question"], state["secret"], state["checking"]), ("Please enter the PIN:", True, False))
    check("and the password is no answer to it", one.hear(0.3), None)
    world.tell(answer="hemlig 1", question="")
    world.tell(answer="hemlig 2", question="Password:")
    check("nor is what was typed for another one", one.hear(0.3), None)
    world.tell(answer="1234", question="Please enter the PIN:")
    check("what was typed for it is", one.hear(), "1234")
    one.say("PAM_PROMPT_ECHO_ON One-time code: ")
    check("an answer may be one that is shown", world.state(lambda state: state["question"])["secret"], False)
    world.tell(answer="77", question="One-time code:")
    one.hear()
    one.say(ASKS)
    world.state(lambda state: state["question"] == "Password:")
    world.tell(answer=PASSWORD, question="")
    check("a password counts for the question of one that came meanwhile", one.hear(), PASSWORD)
    one.say("SUCCESS")
    check("and polkit is told", world.got(answer), ())


def people(world):
    answer = world.asked(people=(0, 1000))
    check("the person whose session it is is asked first", world.states[-1]["person"], 1)
    world.tell(answer="hemlig", question="")
    first = world.conversation()
    world.tell(person=0)
    check("another one can be", world.state(lambda state: state["person"] == 0)["checking"], False)
    check("and the check of the first is left", first.left())
    for odd in (2, -1, 0, "1", None, 1 << 80):
        world.tell(person=odd)
    world.tell(answer=PASSWORD, question="")
    one = world.conversation()
    check("the check is about the other one", one.account, "root")
    one.say(ASKS)
    one.hear()
    one.say("SUCCESS")
    check("who can allow it", world.got(answer), ())


def several(world):
    first, second, third = (world.begin(message=one, cookie=one) for one in ("one", "two", "three"))
    check("the first is shown", world.state(lambda state: state["id"])["message"], "one")
    world.tell(answer=PASSWORD, question="")
    one = world.conversation()
    check("a request that waits can be withdrawn", (world.got(world.call("CancelAuthentication", "(s)", ("two",))), world.got(second)),
          ((), CANCELLED))
    check("and the first is still there", world.states[-1]["message"], "one")
    check("so can the one that is shown", (world.got(world.call("CancelAuthentication", "(s)", ("one",))), world.got(first)),
          ((), CANCELLED))
    check("its check is left", one.left())
    check("the next is shown", world.state(lambda state: state.get("message") == "three")["checking"], False)
    check("and the password for the first is not given for it", world.conversation(1.0), None)
    check("an answer to the first counts for nothing", (world.tell(json.dumps({"id": 1, "answer": PASSWORD, "question": ""}).encode()),
                                                        world.conversation(0.4)), (None, None))
    check("one that there is not can be withdrawn too", world.got(world.call("CancelAuthentication", "(s)", ("none",))), ())
    world.tell(refuse=True)
    check("the last is refused", world.got(third), CANCELLED)
    many = [world.begin(cookie=str(one)) for one in range(11)]
    check("the eleventh at once is not taken", world.got(many[10]), f"{POLKIT}.Error.Failed")
    check("the tenth waits", world.got(many[9], 0.1), "nothing")
    for one in range(10):
        world.state(lambda state: state["id"] == 4 + one)
        world.tell(refuse=True)
    check("and each is asked in its turn", [world.got(one) for one in many[:10]], [CANCELLED] * 10)


def fingers(world):
    answer = world.asked()
    one = world.conversation()
    check("with a stored finger a check begins by itself", (one.account, one.cookie, world.claims, world.releases), ("dev", "cookie", 1, 1))
    one.say("PAM_TEXT_INFO Place your right index finger on the fingerprint reader")
    state = world.state(lambda state: state["finger"])
    check("the reader waits, and which finger it is is not told", (state["said"], state["checking"]), ("", False))
    one.say("PAM_ERROR_MSG Failed to match fingerprint")
    check("a wrong finger is told of", world.state(lambda state: state["trouble"])["trouble"], "finger")
    world.tell(answer="hemlig", question="")
    two = world.conversation()
    two.say(ASKS)
    two.hear()
    two.say("FAILURE")
    check("the reader still waits after a wrong password", world.state(lambda state: state["trouble"] == "password")["finger"])
    one.say("SUCCESS")
    check("a finger allows it", world.got(answer), ())
    done = time.monotonic()
    answer = world.asked()
    one = world.conversation()
    check("right after an answer no finger is taken", time.monotonic() - done > 1.9)
    one.say("PAM_TEXT_INFO Swipe your finger")
    world.state(lambda state: state["finger"])
    world.tell(b'{"dark": true}')
    check("nor in the dark", (one.left(), world.state(lambda state: not state["finger"]) is not None), (True, True))
    world.tell(b'{"dark": false}')
    one = world.conversation()
    check("but after it", one is not None)
    one.say("PAM_TEXT_INFO Swipe your finger")
    world.state(lambda state: state["finger"])
    world.tell(answer=PASSWORD, question="")
    two = world.conversation()
    two.say(ASKS)
    check("the password can be given beside it", two.hear(), PASSWORD)
    two.say("SUCCESS")
    check("and allows it", (world.got(answer), one.left()), ((), True))
    answer = world.asked()
    world.tell(answer=PASSWORD, question="")
    one = world.conversation(1.0)
    one.say("PAM_TEXT_INFO Swipe your finger")
    two = world.conversation(1.0)
    check("a check for the password that got the reader has another one begun", two is not None)
    two.say(ASKS)
    check("which gets the password", (two.hear(), one.hear(0.2)), (PASSWORD, None))
    two.say("SUCCESS")
    check("and allows it too", (world.got(answer), one.left()), ((), True))
    world.taken = True
    answer = world.asked()
    check("with the reader taken none begins", world.conversation(3.0), None)
    world.taken = False
    check("until it is free", world.conversation() is not None)
    world.tell(refuse=True)
    world.got(answer)
    world.asked(people=(0,))
    check("nobody else is asked for a finger", world.conversation(3.0), None)


def no_fingers(world):
    world.asked()
    one = world.conversation()
    one.say(ASKS)
    check("where PAM takes no finger the question is there", world.state(lambda state: state["question"])["question"], "Password:")
    world.tell(answer=PASSWORD, question="Password:")
    check("and answered in that check", one.hear(), PASSWORD)
    one.say("FAILURE")
    world.state(lambda state: state["trouble"])
    check("none begins by itself after that", world.conversation(3.0), None)


def locked(world):
    answer = world.asked()
    world.tell(answer=PASSWORD, question="")
    one = world.conversation()
    guard = open(f"{world.runtime}/mgem-lock.guard", "w")
    os.chmod(guard.name, 0o666)
    guard.write("4242\n")
    guard.flush()
    fcntl.flock(guard, fcntl.LOCK_EX)
    try:
        one.say("SUCCESS")
    except BrokenPipeError:
        pass
    check("a lock screen that starts refuses what is asked, also with the right password", world.got(answer), CANCELLED)
    answer = world.begin()
    check("what comes meanwhile is not shown", world.state(lambda state: state["id"], 0.8), None)
    open(f"{world.runtime}/mgem-locked", "w").close()
    check("but once it was opened", world.state(lambda state: state["id"]) is not None)
    check("the number of the lock screen is left in its file", open(guard.name).read(), "4242\n")
    fcntl.flock(guard, fcntl.LOCK_UN)
    with open(f"{world.runtime}/mgem-hiding", "w") as hiding:
        hiding.write("none")
    check("the black before the lock refuses it too", world.got(answer), CANCELLED)
    os.unlink(hiding.name)


def strangers(world):
    bus = Gio.DBusConnection.new_for_address_sync(world.address, FLAGS)
    check("one who is not polkit cannot ask", world.got(world.begin(bus=bus)), "org.freedesktop.DBus.Error.AccessDenied")
    check("and nothing is shown of it", world.state(lambda state: state["id"], 0.3), None)
    answer = world.asked()
    check("nor withdraw", world.got(world.call("CancelAuthentication", "(s)", ("cookie",), bus=bus)), "org.freedesktop.DBus.Error.AccessDenied")
    to = world.registered[-1][0]
    for new in ("", bus.get_unique_name()):
        bus.emit_signal(to, "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameOwnerChanged",
                        GLib.Variant("(sss)", (POLKIT, world.polkit.get_unique_name(), new)))
    for serial in range(1, 30):
        reply = Gio.DBusMessage.new()
        reply.set_message_type(Gio.DBusMessageType.METHOD_RETURN)
        reply.set_destination(to)
        reply.set_reply_serial(serial)
        reply.set_body(GLib.Variant("(s)", (bus.get_unique_name(),)))
        bus.send_message(reply, Gio.DBusSendMessageFlags.NONE)
    rest(0.3)
    check("nor say that polkit has gone or is somebody else", world.got(world.begin(bus=bus)), "org.freedesktop.DBus.Error.AccessDenied")
    check("polkit's question is still there", (world.got(answer, 0.1), world.states[-1]["id"]), ("nothing", 1))
    world.tell(refuse=True)
    check("nobody to ask is refused", world.got(world.begin(people=())), f"{POLKIT}.Error.Failed")
    check("so is a group", world.got(world.begin(kind="unix-group")), f"{POLKIT}.Error.Failed")
    check("another method is not there", world.got(world.call("Allow", "(s)", ("x",))), "org.freedesktop.DBus.Error.UnknownMethod")
    check("nor another object", world.got(world.call("CancelAuthentication", "(s)", ("x",), path="/org/mgem")).startswith(
        "org.freedesktop.DBus.Error.Unknown"))
    check("wrong arguments are refused", world.got(world.call("CancelAuthentication", "(u)", (1,))), "org.freedesktop.DBus.Error.InvalidArgs")
    odd = 'x"}\n{"id": 9, "message": "y"}\u202e\u2028'
    world.begin(message=odd, people=(54321, 1000), details={"command_line": "x" * 2000000})
    state = world.state(lambda state: state["id"])
    check("a message stays in its line, and one without an account has a number", (state["message"], state["people"][0]), (odd, "54321"))
    world.tell(refuse=True)
    world.state(lambda state: not state["id"])
    check("and it goes on", world.works())
    bus.close_sync(None)


def odd_lines(world):
    world.asked()
    for line in (b"", b"x", b"{", b"[]", b"7", b'"answer"', b'{"id": 1}', b'{"id": 1, "answer": "hemlig"}', b'{"answer": "hemlig", "question": ""}',
                 b'{"id": 1, "answer": "hemlig", "question": ""', b'{"id": 1, "answer": "hemlig \\ud800", "question": ""}',
                 b'{"id": 1, "answer": "hemlig \xff", "question": ""}', b'{"id": 1, "answer": "hemlig\\n", "question": ""}',
                 b'{"id": 1, "answer": "hemlig\\u0000", "question": ""}',
                 b'{"id": 2, "answer": "hemlig", "question": ""}', b'{"id": "1", "answer": "hemlig", "question": ""}',
                 b'{"id": 1, "answer": "hemlig", "question": "", }', b'{"id": 1, "answer": "hemlig", "question": ""} x',
                 b'{"id": 1, "answer": "hemlig\\x", "question": ""}', b'{"id": 1, "answer": "hemlig\t", "question": ""}'):
        world.tell(line)
    check("lines that are none answer nothing", world.conversation(1.0), None)
    check("nor do they refuse it", world.states[-1]["id"], 1)
    whole = json.dumps({"id": 1, "answer": PASSWORD, "question": ""}).encode() + b"\n"
    for part in (whole[:9], whole[9:20], whole[20:]):
        os.write(world.process.stdin.fileno(), part)
        rest(0.1)
    one = world.conversation()
    one.say(ASKS)
    check("one that comes in parts is taken", one.hear(), PASSWORD)
    one.say("FAILURE")
    world.state(lambda state: state["trouble"])
    world.tell(b'{"dark": true}', b'{"id":1,"question":"","answer":"sm\\u00f6r \\ud83d\\ude00\\/"}', b'{"dark": false}', whole[:-1])
    one = world.conversation()
    one.say(ASKS)
    check("of several at once each is, and a second answer waits for the first", (one.hear(), one.hear(0.3)), ("smör 😀/", None))
    world.pull()
    check("it says what it did not understand", b"A line was not understood" in world.errors)


def helpers_that_fail(world):
    answer = world.asked()

    def answered(what):
        world.tell(answer=PASSWORD, question="")
        one = world.conversation()
        what(one)
        state = world.state(lambda state: state["trouble"])
        return state and state["trouble"]
    check("one that ends at once is told of", answered(lambda one: one.close()), "check")
    check("so is one that refuses before it asks", answered(lambda one: one.say("FAILURE")), "check")
    check("one that says something unknown", answered(lambda one: one.say("PASS")), "check")

    def after_the_question(one):
        one.say(ASKS)
        one.hear()
        one.close()
    check("one that ends after the answer has not taken it", answered(after_the_question), "password")
    check("one that says bytes that are no text", answered(lambda one: one.say(b"\xff\xfe\\777\\\n")), "check")
    world.tell(answer=PASSWORD, question="")
    one = world.conversation()
    check("one that hangs", world.state(lambda state: state["checking"]) is not None)
    world.tell(answer="hemlig", question="")
    check("gets no second answer", world.conversation(0.4), None)
    world.tell(refuse=True)
    check("can be left", (world.got(answer), one.left()), (CANCELLED, True))
    answer = world.asked()
    try:
        one.say(ASKS)
        one.say("SUCCESS")
    except OSError:
        pass
    check("and what it says then allows nothing", world.got(answer, 0.5), "nothing")
    world.tell(refuse=True)
    check("it goes on after all that", world.works())


def program(world):
    answer = world.asked()
    world.tell(answer=PASSWORD, question="")
    one = world.conversation()
    check("without a socket polkit's program is started, with the account alone", (one.arguments, one.cookie), (["dev"], "cookie"))
    check("and nothing secret in what others can see", any(word in json.dumps(one.environment) for word in ("sesam", "cookie")), False)
    one.say(ASKS)
    check("it gets the password", one.hear(), PASSWORD)
    one.say("SUCCESS")
    check("and allows it", world.got(answer), ())
    check("it is gone", until(lambda: not os.path.exists(f"/proc/{one.process}")))
    answer = world.asked()
    world.tell(answer=PASSWORD, question="")
    one = world.conversation()
    world.tell(refuse=True)
    check("one that hangs is ended with the request", (world.got(answer), until(lambda: not os.path.exists(f"/proc/{one.process}"))),
          (CANCELLED, True))


def no_helper(world):
    os.rename(PROGRAM, PROGRAM + ".away")
    try:
        answer = world.asked()
        world.tell(answer=PASSWORD, question="")
        state = world.state(lambda state: state["trouble"])
        check("without any helper it says that nothing could be checked", (state["trouble"], state["checking"]), ("check", False))
        world.tell(refuse=True)
        check("and it can be refused", world.got(answer), CANCELLED)
    finally:
        os.rename(PROGRAM + ".away", PROGRAM)


def restarts(world):
    world.asked()
    world.tell(answer=PASSWORD, question="")
    one = world.conversation()
    world.polkit.close_sync(None)
    check("when polkit goes, so does what it asked", world.state(lambda state: not state["id"]), {"id": 0})
    check("and the check", one.left())
    rest(0.5)
    world.polkit = world.join(POLKIT, [("/org/freedesktop/PolicyKit1/Authority", f"{POLKIT}.Authority")])
    check("it reports to the next one", until(lambda: len(world.registered) == 2))
    check("and is asked by that", world.works())
    world.others[1].close_sync(None)
    check("a fingerprint service that goes ends nothing", world.works())


def refused(world):
    check("it reports again when polkit does not take it", len(world.registered), 3)
    check("and says so", (world.pull(), b"There is one already" in world.errors)[1])
    check("then it works", world.works())


def bus_gone(world):
    world.asked()
    limits = open(f"/proc/{world.process.pid}/limits").read()
    check("no memory is written to the disk in a crash", [line.split()[-3:] for line in limits.splitlines() if "core file" in line], [["0", "0", "bytes"]])
    world.polkit.close_sync(None)
    os.kill(int(os.environ["DAEMON"]), signal.SIGKILL)
    check("it ends when the bus does, to be started again", world.code() not in (0, None))


def memory(world):
    process = f"/proc/{world.process.pid}"
    peek = subprocess.run(["/usr/bin/python3", "-I", "-c", f"open('{process}/mem', 'rb')"], user=DEV.pw_uid, group=DEV.pw_gid,
                          extra_groups=[], stderr=subprocess.DEVNULL)
    check("another program of the person cannot look into its memory", peek.returncode, 1)
    # With other letters than the others, as this file and what was read of it are not looked at.
    words, last = ["Wrong" + "Horse7", "Battery" + "Staple8"], "Correct" + "Åsna9"
    answer = world.asked()
    secrets = [form for word in (*words, last) for form in (word.encode(), json.dumps(word)[1:-1].encode())]
    check("and none of it was typed yet", world.places(*secrets), 0)
    for word in words:
        world.tell(answer=word, question="")
        one = world.conversation()
        rest(0.2)
        check("while it is held it is in one place, which is not written to swap", world.places(word.encode()), 1)
        one.say(ASKS)
        one.hear()
        rest(0.2)
        one.say("FAILURE")
        world.state(lambda state: state["trouble"])
    locked = [int(line.split()[1]) for line in open(f"{process}/status") if line.startswith("VmLck")]
    check("such places there are", locked[0] > 0)
    world.tell(answer=last, question="")
    one = world.conversation()
    one.say(ASKS)
    one.hear()
    one.say("SUCCESS")
    world.got(answer)
    rest(0.2)
    check("nothing of what was typed is left in it", world.places(*secrets), 0)
    world.tell(answer="late " + last, question="")
    world.asked()
    world.tell(answer=last, question="")
    world.conversation()
    world.tell(refuse=True)
    world.state(lambda state: not state["id"])
    rest(0.2)
    check("nor after a refusal and an answer that came too late", world.places(*secrets), 0)


def registers(world):
    """The first answer after the start, when Go often writes down the registers of the processor. Not each time, so
    this is run more than once."""
    word = "Wrong" + "Horse7"
    world.asked()
    world.tell(answer=word, question="")
    one = world.conversation()
    rest(0.1)
    check("the first answer is in one place too", world.places(word[:8].encode()), 1)
    one.close()


def too_long(world):
    answer = world.asked()
    world.tell(answer="å" * 255, question="")
    one = world.conversation()
    one.say(ASKS)
    check("what polkit's helper just takes is passed on", one.hear(), "å" * 255)
    one.say("FAILURE")
    world.state(lambda state: state["trouble"])
    world.tell(answer="å" * 255 + "x", question="")
    check("more is told of, since its end would be the answer to the next question", world.state(
        lambda state: state["trouble"] == "check") is not None)
    check("and not checked", world.conversation(0.4), None)
    world.tell(json.dumps({"id": 1, "answer": "x" * 40000, "question": ""}).encode(), b'{"id": 1, "answer": 7, "question": ""}')
    check("nor is a line beyond all limits, or an answer that is no text", world.conversation(0.4), None)
    world.pull()
    check("which it says", world.errors.count(b"A line was not understood"), 2)
    world.tell(refuse=True)
    world.got(answer)
    long = world.asked(message="å" * 20000)
    check("a long message is passed on in full", world.states[-1]["message"] == "å" * 20000, True)
    world.tell(refuse=True)
    world.got(long)
    check("one that nobody could read is refused, and not cut", world.got(world.begin(message="x" * 20001)), f"{POLKIT}.Error.Failed")
    check("a name for a request that the helper would not take is refused", [world.got(world.begin(cookie=one)) for one in ("a\nb", "x" * 4097)],
          [f"{POLKIT}.Error.Failed"] * 2)
    check("and it goes on", world.works())


CASES = [
    (usual, {}), (questions, {}), (people, {}), (several, {}), (fingers, {"fingers": ["right-index-finger"]}),
    (no_fingers, {"fingers": ["right-index-finger"]}), (locked, {}), (strangers, {}), (odd_lines, {}), (helpers_that_fail, {}),
    (program, {"sockets": (RELAY,)}), (no_helper, {"sockets": ()}), (restarts, {}), (refused, {"refusals": 2}), (bus_gone, {}),
    (memory, {}), (too_long, {})] + [(registers, {})] * 12


def main(arguments):
    if subprocess.run(["bash", os.path.join(os.path.dirname(os.path.abspath(__file__)), "container.sh")]).returncode:
        sys.exit(2)
    if os.getuid() != 0:
        sys.exit("This is for the root of a container: it replaces polkit's helper.")
    os.makedirs("/run/polkit", exist_ok=True)
    with open(PROGRAM, "w") as file:
        file.write(RELAYING)
    os.chmod(PROGRAM, 0o755)
    # A container has no login, and polkit's own library asks systemd's for one.
    subprocess.run(["gcc", "-shared", "-fPIC", "-x", "c", "-o", "/tmp/login.so", "-"], check=True, text=True, input="""
        extern char *strdup(const char *);
        int sd_pid_get_session(int pid, char **name) { *name = strdup("1"); return 0; }
        int sd_pidfd_get_session(int fd, char **name) { *name = strdup("1"); return 0; }""")
    alone = subprocess.run(arguments, env={"DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nowhere"}, stdin=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=5)
    check("without a system bus it ends with 3", alone.returncode, 3)
    for case, how in CASES:
        print(f"-- {case.__name__}", flush=True)
        with tempfile.TemporaryDirectory() as folder:
            os.chmod(folder, 0o755)
            with open(f"{folder}/bus.conf", "w") as file:
                file.write(CONFIG.format(f"{folder}/bus"))
            daemon = subprocess.Popen(["dbus-daemon", f"--config-file={folder}/bus.conf", "--nofork", "--print-address"],
                                      stdout=subprocess.PIPE)
            os.environ["DAEMON"] = str(daemon.pid)
            address = daemon.stdout.readline().decode().strip()
            world = World(address, arguments, **how)
            try:
                case(world)
            except Exception as error:
                check(f"{case.__name__} runs to its end", repr(error), "no error")
            finally:
                world.end()
                daemon.kill()
                daemon.wait()


main(sys.argv[1:])
sys.exit(failed)
