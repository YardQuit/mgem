#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""The polkit agent of the session, for PolkitRequests.qml. polkit asks it when a program wants to do
something for the whole computer. Its own library checks the password or the finger; this passes on
what is typed and keeps nothing.

Whenever something changes it prints a line with a JSON object, the request that is shown:
    id        its number, or 0 when there is none, and then nothing else is given
    message   what is to be done, in the words of polkit
    action    the name polkit has for it
    people    the names of those who may allow it
    person    which of them is asked, counted from 0
    question  what PAM asks, or empty
    secret    whether the answer is not to be shown
    checking  whether an answer is being checked
    finger    whether the fingerprint reader waits
    trouble   "password" or "finger" when that was wrong, "check" when nothing could be checked, or empty
    said      what else PAM has said
Each line of its input is an object with the "id" and one of "answer", a text, with the "question" that was
shown, "person", a number, and "refuse". One with "dark" alone tells whether the screens are off. It ends
with its input.

PAM takes a finger before the password, so a request can have two checks, one that waits for the finger and
one that starts when a password was given. A check that is left while it asks for a password counts as a
wrong one where accounts are locked after a few of them (pam_faillock). So fprintd is asked first whether
the finger has a chance, and without that no check starts before there is a password. Only the person whose
session it is is asked for a finger: fprintd wants an administrator to allow a look at those of others."""
import fcntl
import json
import os
import pwd
import re
import resource
import sys
import time

import gi

gi.require_version("Polkit", "1.0")
gi.require_version("PolkitAgent", "1.0")
from gi.repository import Gio, GLib, Polkit, PolkitAgent  # noqa: E402

POLKIT = "org.freedesktop.PolicyKit1"
PATH = "/org/mgem/PolicyKit1/AuthenticationAgent"
INTERFACE = f"""<node><interface name="{POLKIT}.AuthenticationAgent">
<method name="BeginAuthentication"><arg type="s" direction="in"/><arg type="s" direction="in"/>
<arg type="s" direction="in"/><arg type="a{{ss}}" direction="in"/><arg type="s" direction="in"/>
<arg type="a(sa{{sv}})" direction="in"/></method>
<method name="CancelAuthentication"><arg type="s" direction="in"/></method>
</interface></node>"""
FPRINT = "net.reactivated.Fprint"
# How many requests may wait. More are refused.
MOST = 10
# polkit's helper speaks English, whatever the language of the session.
FINGER = re.compile(r"\b(finger|thumb|fingerprint)\b", re.IGNORECASE)
PASSWORD = re.compile(r"\bpassword\b", re.IGNORECASE)
RUNTIME = os.environ.get("XDG_RUNTIME_DIR", "")


class Check:
    """One conversation with PAM about one person."""

    def __init__(self, request):
        self.request = request
        # Whether it waits for a finger, and whether it was given an answer that it has not judged yet.
        self.finger = self.answered = False
        # Whether it was begun for a finger, and has not asked for one yet.
        self.hoping = False
        # What it asks, and whether the answer may be shown.
        self.question = None
        self.session = PolkitAgent.Session.new(Polkit.UnixUser.new(request.people[request.person]), request.cookie)
        self.session.connect("request", self.asked)
        self.session.connect("show-info", self.told, False)
        self.session.connect("show-error", self.told, True)
        self.session.connect("completed", self.completed)

    def start(self):
        self.session.initiate()

    def takes_password(self):
        """Whether it asks for a password, and not for something else such as the number of a key."""
        return not self.question[1] and bool(PASSWORD.search(self.question[0]))

    def answer(self, text):
        self.question = None
        self.answered = True
        self.session.response(text)

    def drop(self):
        """Lets go of it. What it still says is not heard."""
        self.request = None
        self.session.cancel()

    def asked(self, _session, text, shown):
        global fingers
        if self.hoping:
            # The reader was free, so PAM is not set up for fingers.
            fingers = False
        if self.request:
            self.finger = self.answered = False
            self.question = (text.strip(), shown)
            self.request.asked(self)

    def told(self, _session, text, wrong):
        if self.request:
            finger = bool(FINGER.search(text))
            self.finger = self.finger or finger
            self.hoping = self.hoping and not finger
            self.request.told(self, text.strip(), finger, wrong)

    def completed(self, _session, gained):
        if self.request:
            self.request.completed(self, gained)


class Request:
    """Something that polkit wants to have allowed."""
    count = 0

    def __init__(self, message, action, cookie, people, invocation):
        Request.count += 1
        self.id = Request.count
        self.message, self.action, self.cookie, self.people = message, action, cookie, people
        self.invocation = invocation
        self.names = [name_of(uid) for uid in people]
        self.person = people.index(os.getuid()) if os.getuid() in people else 0
        self.checks = []
        # An answer that no check has asked for yet.
        self.held = None
        self.trouble = self.said = ""

    @property
    def asking(self):
        return next((check for check in self.checks if check.question), None)

    @property
    def checking(self):
        return self.held is not None or any(check.answered for check in self.checks)

    def state(self):
        question, shown = self.asking.question if self.asking else ("", False)
        return {"id": self.id, "message": self.message, "action": self.action,
                "people": self.names, "person": self.person,
                "question": question, "secret": not shown, "checking": self.checking,
                "finger": any(check.finger for check in self.checks), "trouble": self.trouble, "said": self.said}

    def wants_finger(self):
        return (self is shown and fingers and not dark and not self.checks and self.held is None
                and self.people[self.person] == os.getuid())

    def seek(self, tries=20):
        """Starts a check for a finger if there are stored ones and the reader is free."""
        def device(found):
            ask_reader(found[0], "ListEnrolledFingers", ("",), lambda stored: listed(found[0], stored[0]))

        def listed(path, stored):
            if stored and self.wants_finger():
                ask_reader(path, "Claim", ("",), lambda _: ask_reader(path, "Release", None, lambda _: free()), taken)

        def free():
            if self.wants_finger():
                self.start(hoping=True)
                show()

        def taken():
            # Such as by the check of an earlier request, which nobody can end.
            if tries > 1:
                GLib.timeout_add(2000, again)

        def again():
            self.seek(tries - 1)
            return False

        if self.wants_finger():
            ask_reader("/net/reactivated/Fprint/Manager", "GetDefaultDevice", None, device)

    def start(self, hoping=False):
        check = Check(self)
        check.hoping = hoping
        self.checks.append(check)
        check.start()

    def answer(self, text, question):
        # Half a letter cannot be passed on, and raises here.
        text.encode()
        if self.checking or "\n" in text or "\0" in text:
            return
        # The question can have changed on the way.
        asking = self.asking
        if asking and question != asking.question[0] and (question or not asking.takes_password()):
            return
        self.trouble = self.said = ""
        if asking:
            asking.answer(text)
        else:
            self.held = text
            self.start()

    def choose(self, person):
        if person in range(len(self.people)) and person != self.person:
            self.drop()
            self.person = person
            self.trouble = self.said = ""
            GLib.timeout_add(1000, begin, self)

    def drop(self):
        self.held = None
        checks, self.checks = self.checks, []
        for check in checks:
            check.drop()

    def asked(self, check):
        if self.held is not None:
            text, self.held = self.held, None
            if check.takes_password():
                check.answer(text)
        show()

    def told(self, check, text, finger, wrong):
        if finger:
            # Which finger is stored is nobody else's business, so its words are not passed on.
            if wrong:
                self.trouble = "finger"
            # The check for a password has taken the reader. The next one finds it taken and asks.
            elif self.held is not None and len(self.checks) == 1:
                self.start()
        elif not check.finger:
            self.said = text
        show()

    def completed(self, check, gained):
        if gained:
            end(self, not is_locked())
            return
        if check in self.checks:
            self.checks.remove(check)
        if check.answered:
            self.trouble = "password"
            if not self.checks:
                self.seek()
        elif self.held is not None and all(other.finger for other in self.checks):
            # It ended before it asked, so the answer has nowhere to go.
            self.held = None
            self.trouble = "check"
        elif not self.checks:
            self.trouble = "check"
        show()


# The first one is shown, unless the screen is locked.
requests = []
shown = None
printed = None
owner = None
loop = GLib.MainLoop()
# Whether PAM takes fingers, as far as is known, and whether the screens are off.
fingers = True
dark = False
# Until then a finger may be on the reader for something else: the last request, the lock screen, the light.
calm = 0
was_locked = False
looking = 0


def calm_down():
    global calm
    calm = time.monotonic() + 2


def ask_reader(path, method, given, then, failed=lambda: None):
    """Calls a method of fprintd, and then one of the two functions."""
    def done(source, result):
        try:
            answer = source.call_finish(result)
        except GLib.Error:
            failed()
            return
        then(answer.unpack())

    interface = f"{FPRINT}.Manager" if path.endswith("/Manager") else f"{FPRINT}.Device"
    bus.call(FPRINT, path, interface, method, GLib.Variant("(s)", given) if given else None, None,
             Gio.DBusCallFlags.NONE, 5000, None, done)


def name_of(uid):
    try:
        person = pwd.getpwuid(uid)
    except KeyError:
        return str(uid)
    return person.pw_gecos.split(",")[0] or person.pw_name


def is_locked():
    """Whether the lock screen hides the session, or is about to, or the black does so until then. While the
    lock screen holds its guard, only an empty file says that it was opened: without one it starts, perhaps
    again after a crash."""
    try:
        # Idle.qml writes the session there that is black.
        with open(f"{RUNTIME}/mgem-hiding") as hiding:
            if hiding.read() == (os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") or "none"):
                return True
    except OSError:
        pass
    try:
        with open(f"{RUNTIME}/mgem-lock.guard") as guard:
            fcntl.flock(guard, fcntl.LOCK_SH | fcntl.LOCK_NB)
        return False
    except BlockingIOError:
        try:
            return os.stat(f"{RUNTIME}/mgem-locked").st_size > 0
        except OSError:
            return True
    except OSError:
        return False


def show():
    """Brings the next request forward when there is room, and prints what has changed."""
    global shown, printed, was_locked
    if shown is None and requests:
        locked = is_locked()
        if was_locked and not locked:
            calm_down()
        was_locked = locked
        if not locked:
            shown = requests[0]
            # A finger that is on the reader as the question comes up is no answer to it.
            GLib.timeout_add(500, begin, shown)
    state = json.dumps(shown.state() if shown else {"id": 0})
    if state != printed:
        printed = state
        print(state, flush=True)


def begin(request):
    left = calm - time.monotonic()
    if left > 0:
        GLib.timeout_add(int(left * 1000) + 1, begin, request)
    elif request is shown:
        request.seek()
    return False


def end(request, allowed):
    """Tells polkit what came of a request. After a refusal it takes no finger for it either."""
    global shown
    if request not in requests:
        return
    requests.remove(request)
    if request is shown:
        shown = None
    if allowed:
        calm_down()
        request.invocation.return_value(None)
    else:
        request.invocation.return_dbus_error(f"{POLKIT}.Error.Cancelled", "Refused")
    request.drop()
    show()


def look():
    """A finger that is to open the lock screen must not allow what is hidden behind it."""
    global looking
    if shown and is_locked():
        end(shown, False)
    show()
    if not requests:
        looking = 0
    return bool(requests)


def darken(now):
    """The touch that is to light the screens must not allow what nobody sees."""
    global dark
    lit = dark and not now
    dark = now
    if dark and shown and not shown.checking:
        shown.drop()
    elif lit:
        calm_down()
        if shown:
            begin(shown)


def called(_bus, sender, _path, _interface, method, given, invocation):
    global looking
    if sender != owner:
        invocation.return_dbus_error("org.freedesktop.DBus.Error.AccessDenied", "Only polkit may ask")
        return
    given = given.unpack()
    if method == "CancelAuthentication":
        for request in [one for one in requests if one.cookie == given[0]]:
            end(request, False)
        invocation.return_value(None)
        return
    action, message, _icon, _details, cookie, identities = given
    people = [about["uid"] for kind, about in identities if kind == "unix-user"]
    if not people or len(requests) >= MOST:
        invocation.return_dbus_error(f"{POLKIT}.Error.Failed", "Nobody can be asked")
        return
    if not looking:
        looking = GLib.timeout_add(200, look)
    requests.append(Request(message, action, cookie, people, invocation))
    show()


def register(pause=2):
    """Reports to polkit, again and again while another agent is there."""
    try:
        login = Polkit.UnixSession.new_for_process_sync(os.getpid(), None)
        language = os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG") or "C"
        Polkit.Authority.get_sync(None).register_authentication_agent_sync(login, language, PATH, None)
    except GLib.Error as error:
        print(f"polkit does not take this agent: {error.message}", file=sys.stderr, flush=True)
        GLib.timeout_add_seconds(pause, retry, owner, min(60, pause * 2))


def retry(asked, pause):
    if owner and owner == asked:
        register(pause)
    return False


def appeared(_bus, _name, name_owner):
    global owner
    owner = name_owner
    register()


def vanished(_bus, _name):
    global owner
    owner = None
    for request in list(requests):
        end(request, False)


def heard(line):
    try:
        said = json.loads(line)
        if "dark" in said:
            darken(bool(said["dark"]))
            show()
            return
        if not shown or said["id"] != shown.id:
            return
        if "answer" in said:
            shown.answer(said["answer"], said["question"])
        elif "person" in said:
            shown.choose(said["person"])
        elif "refuse" in said:
            end(shown, False)
    except (KeyError, TypeError, ValueError):
        # Without the line, which could have a password in it.
        print("A line was not understood", file=sys.stderr, flush=True)
    show()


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


# What is typed must not end up in what a crash leaves on the disk.
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
bus.register_object(PATH, Gio.DBusNodeInfo.new_for_xml(INTERFACE).interfaces[0], called, None, None)
Gio.bus_watch_name_on_connection(bus, POLKIT, Gio.BusNameWatcherFlags.AUTO_START, appeared, vanished)
GLib.io_add_watch(open(0, "rb", buffering=0), GLib.PRIORITY_DEFAULT, GLib.IOCondition.IN | GLib.IOCondition.HUP, readable)
loop.run()
