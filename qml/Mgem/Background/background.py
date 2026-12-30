#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Hears from the programs that run in the background and have an icon (StatusNotifierItem), for the menu bar, which
gets only short and checked data from here:

    background.py FOLDER         FOLDER is for the pictures alone

It is the service that programs tell their icons to, or listens to that of another desktop when there is one. It reads
requests from its standard input, a JSON object on each line with an "id", and what is to be done as "do":

    hello
    activate, middle   number                    what the left and the middle button do
    scroll             number delta sideways
    menu               number line               opens the menu of a program, or that of a line in it; 0 is the first
    choose             number line entry text    does what the line with the id "entry" in it does, if that still has
                                                 this text
    leave                                        the menu is not seen any more

Each is answered at once by a line with "heard", the id. The other lines are:

    programs    all there are, the newest first, each with a "number", which stays the same as long as it runs; a "key" that its choices
                are kept under; the "name"; the "program" that runs and the "id" that it gives itself; "picture", the
                name of a PNG in FOLDER, and "icon", the name of its icon when that is from the icon theme, both can be
                empty; "passive" and "attention";
                "menu", whether it has one, and "only", whether it has nothing else
    menu        the "number", the "line", and its "lines", null when the program does not answer. One has "divides", or an
                "id", a "text", and whether it is "off", "ticked" and has "more" below it
    opens       the number of a program that was to be activated and knows only its menu

A program can say anything, as often as it likes. outside.py cuts what it says. Here is how often it is asked, how many
icons there can be, and that nobody waits for one that does not answer. This never opens a file that a program names:
icons.py in ../Pictures does, in a process of its own. A message that is too large for the memory allowed here ends
this, and the menu bar starts it again."""
import contextlib
import hashlib
import json
import os
import re
import resource
import sys
import time

from gi.repository import Gio, GLib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import outside  # noqa: E402

BUS, WATCHER, ITEM, MENU = ("org.freedesktop.DBus", "org.kde.StatusNotifierWatcher", "org.kde.StatusNotifierItem",
                            "com.canonical.dbusmenu")
WATCHER_PATH = "/StatusNotifierWatcher"
WATCHER_XML = f"""<node><interface name="{WATCHER}">
<property name="RegisteredStatusNotifierItems" type="as" access="read"/>
<property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
<property name="ProtocolVersion" type="i" access="read"/>
<method name="RegisterStatusNotifierItem"><arg type="s" direction="in"/></method>
<method name="RegisterStatusNotifierHost"><arg type="s" direction="in"/></method>
<signal name="StatusNotifierItemRegistered"><arg type="s"/></signal>
<signal name="StatusNotifierItemUnregistered"><arg type="s"/></signal>
<signal name="StatusNotifierHostRegistered"/></interface></node>"""
# Icons in all, from one program, and that are asked about before they count.
MOST_ITEMS, MOST_EACH, MOST_ASKED = 32, 4, 200
# Bytes for this process.
MOST_MEMORY = 1_000_000_000
# Seconds for an answer; between two readings of the same, and after one that had a new picture; and for each byte.
PATIENCE, PAUSE, PICTURE_PAUSE, BYTE_PAUSE = 5, 0.5, 2, 1 / 4_000_000
# How many changes between two readings are heard, and for how many seconds one that says more is not listened to.
MOST_CHANGES, DEAF = 200, 10
# How often one that does not answer is asked, and a file that is not there is looked for, each time after twice as long.
MOST_TRIES = 5
MOST_LOOKS = 5
# Pictures that are read at a time, and names of those that were sent that are remembered.
AT_ONCE, MOST_KNOWN = 3, 300
# Pictures in FOLDER of one program, and in all.
MOST_OWN, MOST_KEPT = 20, 300
MISSING = ("UnknownMethod", "UnknownObject", "UnknownInterface", "ServiceUnknown", "NameHasNoOwner")


def say(**what):
    print(json.dumps(what), flush=True)


def missing(error):
    """Returns whether what was asked for is not there, unlike an answer that did not come."""
    return (Gio.DBusError.get_remote_error(error) or "").endswith(MISSING)


def program_of(process):
    """Returns the name of the program that runs as a process: that of its app for Flatpak, or else that of its file
    without the version."""
    with contextlib.suppress(OSError):
        with open(f"/proc/{process}/cgroup", encoding="utf-8", errors="replace") as file:
            found = re.search(r"/app-flatpak-(\S+)-\d+\.scope", file.read(10000))
        name = re.sub(r"\\x([0-9a-f]{2})", lambda code: chr(int(code[1], 16)), found[1]) if found else re.sub(
            r"(?<=[^\d.])[\d.]+$", "", os.path.basename(os.readlink(f"/proc/{process}/exe").removesuffix(" (deleted)")))
        return outside.seen(name)[:outside.MOST_ID]
    return ""


def layout_of(line):
    """Returns the question for the menu of a line: the interface, the method and what goes with it. Only one level is
    asked for, so that it does not matter how deep a menu is, or whether it leads back to itself."""
    wanted = ["type", "label", "enabled", "visible", "toggle-state", "children-display"]
    return MENU, "GetLayout", GLib.Variant("(iias)", (line, 1, wanted))


class Follower:
    """Reads something of a program, and again when that says that it has changed: soon, but the next time after a pause,
    which is longer for much. A kind of it has "question", the interface, the method and what goes with it, and gets
    the answer by take() or the error by refuse()."""

    def __init__(self, bus, owner, path, interface):
        self.bus, self.owner, self.path, self.interface = bus, owner, path, interface
        self.ended, self.reading, self.again, self.due, self.after = False, False, False, 0, 0
        self.listening, self.changes = 0, 0

    def soon(self, wait=0):
        """Reads after so many seconds, or when the pause is over."""
        if self.reading:
            self.again = True
        elif not self.due and not self.ended:
            self.due = GLib.timeout_add(int(1000 * max(wait, self.after - time.monotonic(), 0)), self.read)

    def heard(self, _bus, _owner, _path, _interface, signal, _given):
        if self.ended:
            return
        self.changes += 1
        self.changed(signal)
        if self.changes > MOST_CHANGES and self.listening:
            self.deafen()
            if self.due:
                GLib.source_remove(self.due)
                self.due = 0
            self.after = time.monotonic() + DEAF
        self.soon()

    def changed(self, signal):
        """Is told the name of each signal."""

    def deafen(self):
        if self.listening:
            self.bus.signal_unsubscribe(self.listening)
            self.listening = 0

    def read(self):
        self.due, self.reading, self.again, self.changes = 0, True, False, 0
        if not self.listening:
            self.listening = self.bus.signal_subscribe(self.owner, self.interface, None, self.path, None,
                                                       Gio.DBusSignalFlags.NONE, self.heard)
        self.call(*self.question, self.answered)
        return False

    def call(self, interface, method, given, then=None):
        """Asks the program something. "then" gets the bus and the result."""
        self.bus.call(self.owner, self.path, interface, method, given, None, Gio.DBusCallFlags.NO_AUTO_START,
                      PATIENCE * 1000, None, then)

    def answered(self, bus, result):
        self.reading = False
        if self.ended:
            return
        try:
            answer = bus.call_finish(result)
        except GLib.Error as error:
            self.after = max(self.after, time.monotonic() + PAUSE)
            self.refuse(error)
        else:
            self.after = max(self.after, time.monotonic() + PAUSE + answer.get_size() * BYTE_PAUSE)
            self.take(answer)
        if self.again:
            self.soon()

    def end(self):
        self.ended = True
        self.deafen()
        if self.due:
            GLib.source_remove(self.due)


class Item(Follower):
    """The icon of a program. "facts" is what is told of it, or None before the program has answered."""

    question = (BUS + ".Properties", "GetAll", GLib.Variant("(s)", (ITEM,)))

    def __init__(self, items, number, owner, path, process):
        super().__init__(items.bus, owner, path, ITEM)
        self.items, self.number, self.process = items, number, process
        self.program, self.facts, self.tries = program_of(process), None, 0
        self.id, self.key, self.menu = "", "", ""
        # How often it was looked for again which program it is.
        self.looks = 0
        # Whether the program has nothing but its menu, as it did not know what the left button asks for.
        self.idle = False
        # What the picture is made of, whether that is to be read though it is the same, and how often it failed.
        self.wanted, self.renewed, self.failed, self.picture, self.retry = None, False, 0, "", 0
        # The name in the icon theme by which the picture was found, or empty.
        self.icon = ""
        self.leaving = Gio.bus_watch_name_on_connection(self.bus, owner, Gio.BusNameWatcherFlags.NONE, None,
                                                        lambda *_: self.items.remove(self))
        self.soon()

    def changed(self, signal):
        self.renewed = self.renewed or signal in ("NewIcon", "NewAttentionIcon")

    def refuse(self, error):
        self.tries += 1
        # One that is new can still be on its way to having an icon.
        if self.tries >= MOST_TRIES if self.facts is None else missing(error):
            self.items.remove(self)
        else:
            self.soon(2 ** self.tries)

    def take(self, answer):
        if answer.get_type_string() != "(a{sv})":
            self.items.remove(self)
            return
        self.tries, told = 0, outside.properties(answer.get_child_value(0))
        state = outside.start(told("Status"), 20)
        # Which file it runs cannot always be seen while a program starts. 1Password was found so.
        if not self.program and self.process:
            self.program, self.key = program_of(self.process), ""
            if not self.program and self.looks < MOST_LOOKS:
                self.looks += 1
                self.soon(self.looks)
        given, name = outside.names(told, self.program)
        # Both stay as they were at first.
        self.id = self.id or given
        self.key = self.key or outside.key(self.program, self.id) or name
        icon, files, pixels = outside.icon(told, state == "NeedsAttention")
        self.menu = outside.start(told("Menu"), outside.MOST_PATH)
        if self.menu in ("/", "/NO_DBUSMENU") or not GLib.Variant.is_object_path(self.menu):
            self.menu = ""
        self.facts = {"number": self.number, "key": self.key, "name": name,
                      "program": self.program, "id": self.id, "passive": state == "Passive",
                      "attention": state == "NeedsAttention", "menu": self.menu != "",
                      "only": self.menu != "" and (self.idle or outside.flag(told("ItemIsMenu")))}
        self.draw(("files", icon, *files) if files or icon and not pixels else ("sent", *pixels) if pixels else None)
        self.items.changed()

    def draw(self, wanted):
        """Has the picture read when it is another one. The one before stays until then."""
        if wanted == self.wanted and not (self.renewed and wanted and wanted[0] == "files"):
            return
        self.wanted, self.renewed, self.failed = wanted, False, 0
        if self.retry:
            GLib.source_remove(self.retry)
            self.retry = 0
        if wanted:
            self.items.pictures.read(self)
        else:
            self.picture, self.icon = "", ""

    def drawn(self, wanted, name, icon=""):
        """Gets the name of the PNG that was made of what was wanted, or an empty one, and that of the icon when it is
        from the icon theme."""
        if self.ended or wanted != self.wanted:
            return
        self.picture, self.icon = name, icon
        if not name and wanted[0] == "files" and self.failed < MOST_TRIES:
            # Some programs write the file a little later.
            self.failed += 1
            self.retry = GLib.timeout_add_seconds(2 ** (self.failed - 1), self.look_again)
        self.items.changed()

    def look_again(self):
        self.retry = 0
        self.items.pictures.read(self)
        return False

    def end(self):
        super().end()
        Gio.bus_unwatch_name(self.leaving)
        if self.retry:
            GLib.source_remove(self.retry)

    def activate(self):
        def done(bus, result):
            try:
                bus.call_finish(result)
            except GLib.Error as error:
                if self.ended or not missing(error):
                    return
                # It has gone, or does not know this.
                self.soon()
                if self.facts["menu"]:
                    self.idle = True
                    say(opens=self.number)
        self.call(ITEM, "Activate", GLib.Variant("(ii)", (0, 0)), done)

    def tell(self, line, event):
        """Tells what happens to a line of the menu."""
        self.bus.call(self.owner, self.menu, MENU, "Event", GLib.Variant("(isvu)", (line, event, GLib.Variant("s", ""), 0)),
                      None, Gio.DBusCallFlags.NO_AUTO_START, PATIENCE * 1000, None, None)

    def choose(self, line, number, text):
        """Does what a line in the menu of a line does. The menu can have changed since it was seen, so it is looked at
        again: the line with that number has to have the same text, or else it is the only one that has it."""
        def done(bus, result):
            try:
                lines = outside.lines(bus.call_finish(result)) or []
            except GLib.Error:
                return
            same = [one for one in lines if one.get("text") == text]
            same = [one for one in same if one["id"] == number] or same
            if len(same) == 1 and not same[0]["off"]:
                self.tell(same[0]["id"], "clicked")
        self.bus.call(self.owner, self.menu, *layout_of(line), None, Gio.DBusCallFlags.NO_AUTO_START, PATIENCE * 1000, None,
                      done)


class Pictures:
    """Has the pictures of the programs read, some at a time and one of each program. Those that have failed wait for
    the others. A program has only so many in the folder. "items" has all icons as "found"."""

    def __init__(self, items, folder):
        self.items, self.folder, self.waiting, self.busy, self.known = items, folder, {}, set(), {}
        # The names of those in the folder, each with the program that had it last, the oldest first.
        self.owners = {}
        with contextlib.suppress(FileNotFoundError):
            with os.scandir(folder) as files:
                self.owners = {file.name: "" for file in sorted(files, key=lambda one: one.stat().st_mtime)
                               if file.name.endswith(".png")}

    def read(self, item):
        name = self.known.get(self.mark(item.wanted))
        if name in self.owners:
            self.keep(item, name)
            item.drawn(item.wanted, name)
        else:
            item.after = max(item.after, time.monotonic() + PICTURE_PAUSE)
            self.waiting[item] = None
            self.begin()

    def keep(self, item, name):
        """Remembers whose picture this is, and takes away older ones of that program, or of all, when there are too
        many. Those that are shown now stay."""
        self.owners.pop(name, None)
        self.owners[name] = item.program
        shown = {name, *(one.picture for one in self.items.found.values())}
        own = [one for one, owner in self.owners.items() if owner == item.program]
        for names, most in ((own, MOST_OWN), (list(self.owners), MOST_KEPT)):
            for old in [one for one in names if one not in shown][:max(0, len(names) - most)]:
                self.owners.pop(old, None)
                with contextlib.suppress(FileNotFoundError):
                    os.unlink(os.path.join(self.folder, old))

    @staticmethod
    def mark(wanted):
        """Returns what a picture that was sent is remembered by, or None for a file, which can change."""
        kind, *given = wanted
        return hashlib.sha256(f"{given[0]} {given[1]} ".encode() + given[2]).digest() if kind == "sent" else None

    def begin(self):
        for item in sorted(self.waiting, key=lambda one: one.failed):
            if len(self.busy) >= AT_ONCE:
                break
            if not any(one.owner == item.owner or (item.process and one.process == item.process) for one in self.busy):
                del self.waiting[item]
                if item.wanted and not item.ended:
                    self.busy.add(item)
                    self.start(item, item.wanted)

    def start(self, item, wanted):
        kind, *given = wanted
        data = given.pop() if kind == "sent" else None

        def done(process, result):
            self.busy.discard(item)
            try:
                _, output, _ = process.communicate_finish(result)
                told = output.get_data().decode().strip() if process.get_successful() else ""
            except GLib.Error:
                told = ""
            name, _, icon = told.partition(" ")
            if name:
                self.keep(item, name)
            if data and name:
                self.known[self.mark(wanted)] = name
                if len(self.known) > MOST_KNOWN:
                    del self.known[next(iter(self.known))]
            item.drawn(wanted, name, icon)
            self.begin()
        process = Gio.Subprocess.new(
            ["/usr/bin/python3", "-I", os.path.join(HERE, "../Pictures/icons.py"), self.folder, kind, *map(str, given)],
            Gio.SubprocessFlags.STDIN_PIPE | Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE)
        process.communicate_async(GLib.Bytes.new(data or b""), None, done)


class Menu(Follower):
    """The menu of a program that is seen now, one level of it."""

    def __init__(self, item, line):
        super().__init__(item.bus, item.owner, item.menu, MENU)
        self.item, self.line, self.question = item, line, layout_of(line)
        # Some fill it only now, and answer whether it is another one then.
        self.call(MENU, "AboutToShow", GLib.Variant("(i)", (line,)), self.shown)
        item.tell(line, "opened")
        self.read()

    def shown(self, bus, result):
        with contextlib.suppress(GLib.Error):
            answer = bus.call_finish(result)
            if answer.get_type_string() == "(b)" and answer.get_child_value(0).get_boolean() and not self.ended:
                self.soon()

    def take(self, answer):
        say(menu={"number": self.item.number, "line": self.line, "lines": outside.lines(answer)})

    def refuse(self, _error):
        say(menu={"number": self.item.number, "line": self.line, "lines": None})

    def end(self):
        super().end()
        self.item.tell(self.line, "closed")


class Items:
    """The icons that programs have told of, to us or to another desktop's service."""

    def __init__(self, bus, folder):
        self.bus, self.pictures, self.menu = bus, Pictures(self, folder), None
        self.found, self.asked, self.count, self.told, self.due = {}, set(), 0, None, 0
        # The unique name of another's service, and what is heard from it.
        self.others, self.hearing = None, 0
        bus.register_object(WATCHER_PATH, Gio.DBusNodeInfo.new_for_xml(WATCHER_XML).interfaces[0], self.called,
                            self.value, None)
        Gio.bus_own_name_on_connection(bus, f"org.kde.StatusNotifierHost-{os.getpid()}", Gio.BusNameOwnerFlags.NONE,
                                       None, None)
        # Where another has the name, ours is next.
        Gio.bus_own_name_on_connection(bus, WATCHER, Gio.BusNameOwnerFlags.NONE, None, None)
        Gio.bus_watch_name_on_connection(bus, WATCHER, Gio.BusNameWatcherFlags.NONE, self.served, None)
        self.changed()

    def served(self, _bus, _name, owner):
        """Learns who has the service now."""
        if self.hearing:
            self.bus.signal_unsubscribe(self.hearing)
            self.hearing = 0
        if owner == self.bus.get_unique_name():
            self.others = None
            self.bus.emit_signal(None, WATCHER_PATH, WATCHER, "StatusNotifierHostRegistered", None)
            return
        self.others = owner
        self.hearing = self.bus.signal_subscribe(owner, WATCHER, None, WATCHER_PATH, None, Gio.DBusSignalFlags.NONE,
                                                 self.heard)
        self.ask(owner, WATCHER_PATH, WATCHER, "RegisterStatusNotifierHost",
                 GLib.Variant("(s)", (f"org.kde.StatusNotifierHost-{os.getpid()}",)))
        self.ask(owner, WATCHER_PATH, BUS + ".Properties", "Get",
                 GLib.Variant("(ss)", (WATCHER, "RegisteredStatusNotifierItems")), self.listed)

    def ask(self, name, path, interface, method, given, then=lambda answer: None):
        """Calls "then" with the answer, or with None."""
        def done(bus, result):
            try:
                answer = bus.call_finish(result)
            except GLib.Error:
                answer = None
            then(answer)
        self.bus.call(name, path, interface, method, given, None, Gio.DBusCallFlags.NO_AUTO_START, PATIENCE * 1000, None,
                      done)

    def listed(self, answer):
        names = answer.get_child_value(0).get_variant() if answer and answer.get_type_string() == "(v)" else None
        if names is not None and names.get_type_string() == "as":
            for at in range(min(2 * MOST_ITEMS, names.n_children())):
                self.add(outside.start(names.get_child_value(at), 1000), "")

    def heard(self, _bus, _owner, _path, _interface, signal, given):
        """Hears from another's service."""
        name = outside.start(given.get_child_value(0), 1000) if given.n_children() else ""
        if signal == "StatusNotifierItemRegistered":
            self.add(name, "")
        elif signal == "StatusNotifierItemUnregistered":
            for item in [one for one in self.found.values() if one.known == name]:
                self.remove(item)

    def called(self, _bus, sender, _path, _interface, method, given, invocation):
        if method == "RegisterStatusNotifierItem":
            self.add(outside.start(given.get_child_value(0), 1000), sender)
        invocation.return_value(None)

    def value(self, _bus, _sender, _path, _interface, name):
        return {"RegisteredStatusNotifierItems": lambda: GLib.Variant("as", [
                    item.owner + item.path for item in self.found.values()]),
                "IsStatusNotifierHostRegistered": lambda: GLib.Variant("b", True),
                "ProtocolVersion": lambda: GLib.Variant("i", 0)}[name]()

    def add(self, known, sender):
        """Takes an icon in by the name of its program on the bus, its path there or both, as programs give it. The
        sender is the one that told of it, and tells only of its own; it is empty for another desktop's service, which
        tells of all."""
        name, slash, path = known.partition("/")
        name, path = name or sender, slash + path or "/StatusNotifierItem"
        teller = sender or name
        asked = teller, name, path
        if not Gio.dbus_is_name(name) or not GLib.Variant.is_object_path(path) or asked in self.asked \
                or len(self.asked) >= MOST_ASKED or sum(one[0] == teller for one in self.asked) >= MOST_EACH:
            return
        self.asked.add(asked)

        def owned(answer):
            owner = outside.start(answer.get_child_value(0), 300) if answer else ""
            if owner in ("", sender) or not sender:
                self.process_of(owner, lambda process: admit(owner, process, True))
            else:
                # Programs of KDE tell by one connection of an icon that is on another one of theirs.
                self.process_of(sender, lambda own: self.process_of(owner, lambda process:
                                                                    admit(owner, process, own and own == process)))

        def admit(owner, process, own):
            self.asked.remove(asked)
            if owner and own:
                self.admit(known, owner, path, process)
        self.ask(BUS, "/org/freedesktop/DBus", BUS, "GetNameOwner", GLib.Variant("(s)", (name,)), owned)

    def process_of(self, owner, then):
        """Calls "then" with the number of the process that has a connection, or with 0."""
        self.ask(BUS, "/org/freedesktop/DBus", BUS, "GetConnectionUnixProcessID", GLib.Variant("(s)", (owner,)),
                 lambda told: then(told.unpack()[0] if told else 0))

    def admit(self, known, owner, path, process):
        for item in self.found.values():
            if (item.owner, item.path) == (owner, path):
                item.soon()
                return
        same = [item for item in self.found.values() if item.owner == owner or (process and item.process == process)]
        if len(same) >= MOST_EACH or len(self.found) >= MOST_ITEMS:
            return
        self.count += 1
        item = self.found[self.count] = Item(self, self.count, owner, path, process)
        item.known = known
        self.announce("StatusNotifierItemRegistered", item)

    def announce(self, signal, item):
        if not self.others:
            self.bus.emit_signal(None, WATCHER_PATH, WATCHER, signal, GLib.Variant("(s)", (item.owner + item.path,)))

    def remove(self, item):
        if self.found.pop(item.number, None):
            item.end()
            if self.menu and self.menu.item == item:
                self.leave()
            self.announce("StatusNotifierItemUnregistered", item)
            self.changed()

    def changed(self):
        """Tells the programs soon, once for all that changes together."""
        if not self.due:
            self.due = GLib.timeout_add(100, self.tell)

    def tell(self):
        self.due = 0
        programs = [item.facts | {"picture": item.picture, "icon": item.icon}
                    for item in reversed(self.found.values()) if item.facts]
        if programs != self.told:
            self.told = programs
            say(programs=programs)
        return False

    def leave(self):
        if self.menu:
            self.menu.end()
            self.menu = None

    def do(self, what, number=0, line=0, **more):
        """Does what the menu bar asks for."""
        item = self.found.get(number)
        if what == "leave":
            self.leave()
        elif not item or not item.facts:
            return
        elif what == "activate":
            item.activate()
        elif what == "middle":
            item.call(ITEM, "SecondaryActivate", GLib.Variant("(ii)", (0, 0)))
        elif what == "scroll":
            way = "horizontal" if more["sideways"] else "vertical"
            item.call(ITEM, "Scroll", GLib.Variant("(is)", (more["delta"], way)))
        elif what == "menu" and item.menu:
            self.leave()
            self.menu = Menu(item, line)
        elif what == "choose" and item.menu:
            item.choose(line, more["entry"], more["text"])


def main(folder):
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    # What reads the pictures sets a limit of its own.
    resource.setrlimit(resource.RLIMIT_AS, (MOST_MEMORY, resource.getrlimit(resource.RLIMIT_AS)[1]))
    loop, rest = GLib.MainLoop(), bytearray()
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    items = Items(bus, folder)

    def readable(source, _condition):
        data = source.read(65536)
        if not data:
            loop.quit()
            return False
        *lines, left = (rest + data).split(b"\n")
        rest[:] = left
        for line in lines:
            asked = json.loads(line)
            say(heard=asked.pop("id"))
            items.do(asked.pop("do"), **asked)
        return True

    # Before anything that programs say.
    GLib.io_add_watch(open(0, "rb", buffering=0), GLib.PRIORITY_HIGH, GLib.IOCondition.IN | GLib.IOCondition.HUP, readable)
    loop.run()


if __name__ == "__main__":
    main(sys.argv[1])
