#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""A made-up program that runs in the background, for the tests: it has an icon in the bar
(StatusNotifierItem) and a menu (com.canonical.dbusmenu), and writes down what is asked of it.

    made_up_background.py ID LOG [name=value...]

    title, tooltip, status   what it says of itself
    long=N                   N letters more in its id, its title and the name of its icon
    icon, folder             the name of its icon, and a folder of its own that has it
    overlay                  the name of a second icon, to be put over the first
    picture                  or a picture it draws: plane, face, rings, key, wheel, disc, square
    draw                     only writes that picture, 64 points wide, to this file
    side=N                   the picture is that wide, and of one colour
    sizes=false              the picture says that it is larger than it is
    menu                     usual, none, empty, silent, wordless (its answers have nothing in them), huge (5000
                             long lines), crowded (10000 lines), deep, looped, twice (a line in two places), underscores (a million), wide (letters as wide as many and
                             signs on signs), or swapped: the texts of two lines change places when there is a file
                             LOG.go, or each time that the menu changes
    onlymenu=yes             it has nothing but the menu
    idle=yes                 it does not know what the left button asks for
    late=N                   and says so only after N milliseconds
    apart=yes                it tells of its icon by another connection than the one that has it, as programs of KDE do
    claims=yes               it tells of icons of whoever comes to the bus, which these do not have
    icons=N                  so many icons on its connection
    hides=N                  others cannot see which program it is for the first N milliseconds
    changes=N                its title, picture and menu change every N milliseconds
    watcher=yes              it is the desktop's service for such icons itself, and tells only of its own
    flood=N                  N more programs come and go, and the title changes all the time"""
import ctypes
import math
import os
import re
import sys

import cairo
from gi.repository import Gio, GLib

ITEM = """<node><interface name="org.kde.StatusNotifierItem">
<property name="Category" type="s" access="read"/><property name="Id" type="s" access="read"/>
<property name="Title" type="s" access="read"/><property name="Status" type="s" access="read"/>
<property name="IconName" type="s" access="read"/><property name="IconThemePath" type="s" access="read"/>
<property name="OverlayIconName" type="s" access="read"/>
<property name="IconPixmap" type="a(iiay)" access="read"/><property name="ToolTip" type="(sa(iiay)ss)" access="read"/>
<property name="ItemIsMenu" type="b" access="read"/><property name="Menu" type="o" access="read"/>
<method name="Activate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
<method name="SecondaryActivate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
<method name="Scroll"><arg type="i" direction="in"/><arg type="s" direction="in"/></method>
<signal name="NewTitle"/><signal name="NewIcon"/><signal name="NewStatus"><arg type="s"/></signal>
</interface></node>"""
WATCHER = """<node><interface name="org.kde.StatusNotifierWatcher">
<property name="RegisteredStatusNotifierItems" type="as" access="read"/>
<property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
<property name="ProtocolVersion" type="i" access="read"/>
<method name="RegisterStatusNotifierItem"><arg type="s" direction="in"/></method>
<method name="RegisterStatusNotifierHost"><arg type="s" direction="in"/></method>
<signal name="StatusNotifierItemRegistered"><arg type="s"/></signal>
<signal name="StatusNotifierItemUnregistered"><arg type="s"/></signal>
</interface></node>"""
MENU = """<node><interface name="com.canonical.dbusmenu">
<property name="Version" type="u" access="read"/><property name="Status" type="s" access="read"/>
<property name="TextDirection" type="s" access="read"/><property name="IconThemePath" type="as" access="read"/>
<method name="GetLayout"><arg type="i" direction="in"/><arg type="i" direction="in"/><arg type="as" direction="in"/>
<arg type="u" direction="out"/><arg type="(ia{sv}av)" direction="out"/></method>
<method name="AboutToShow"><arg type="i" direction="in"/><arg type="b" direction="out"/></method>
<method name="Event"><arg type="i" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="in"/>
<arg type="u" direction="in"/></method>
<signal name="LayoutUpdated"><arg type="u"/><arg type="i"/></signal>
</interface></node>"""


def draw(name, side):
    """Returns a drawing in the manner of the icons that well-known programs have, none of them copied."""
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, side, side)
    pen = cairo.Context(surface)
    pen.scale(side / 24, side / 24)

    def plate(colour, square=False):
        pen.set_source_rgb(*colour)
        if square:
            for x, y, turn in ((19, 5, -90), (19, 19, 0), (5, 19, 90), (5, 5, 180)):
                pen.arc(x, y, 5, math.radians(turn), math.radians(turn + 90))
        else:
            pen.arc(12, 12, 12, 0, 2 * math.pi)
        pen.fill()
        pen.set_source_rgb(1, 1, 1)

    if name == "plane":
        plate((0.16, 0.6, 0.85))
        for x, y in ((5, 12), (19, 6), (16, 18), (11, 14.5)):
            pen.line_to(x, y)
        pen.fill()
    elif name == "face":
        plate((0.35, 0.4, 0.95), True)
        pen.arc(12, 12, 7, 0, 2 * math.pi)
        pen.fill()
        pen.set_source_rgb(0.35, 0.4, 0.95)
        for x in (9.5, 14.5):
            pen.arc(x, 12, 1.6, 0, 2 * math.pi)
            pen.fill()
    elif name == "rings":
        plate((0, 0.5, 0.78))
        pen.set_line_width(1.8)
        for x, size in ((5.5, 2), (12, 3.6), (18.5, 2)):
            pen.new_sub_path()
            pen.arc(x, 12, size, 0, 2 * math.pi)
            pen.stroke()
    elif name == "key":
        plate((0.3, 0.62, 0.2))
        pen.set_source_rgb(0.1, 0.14, 0.1)
        pen.arc(12, 8.5, 3.6, 0, 2 * math.pi)
        pen.rectangle(10.8, 11, 2.4, 9)
        pen.rectangle(13, 16, 2.6, 2)
        pen.fill()
    elif name == "wheel":
        plate((0.09, 0.12, 0.2))
        pen.set_line_width(1.6)
        pen.arc(15.5, 8.5, 3.6, 0, 2 * math.pi)
        pen.stroke()
        pen.arc(8, 16, 2.4, 0, 2 * math.pi)
        pen.fill()
        pen.set_line_width(2.6)
        pen.move_to(8, 16)
        pen.line_to(13.5, 11)
        pen.stroke()
    else:
        plate((0.8, 0.2, 0.2), name == "square")
    return surface


def pixels(name, side, false_size):
    """Returns a drawing as D-Bus has it: opacity, red, green and blue of each point, not multiplied."""
    data, out = bytes(draw(name, side).get_data()), bytearray()
    for at in range(0, len(data), 4):
        blue, green, red, alpha = data[at:at + 4]
        out += bytes([alpha, *(min(255, part * 255 // max(1, alpha)) for part in (red, green, blue))])
    return (20000, 20000, bytes(out[:64])) if false_size else (side, side, bytes(out))


def layout(kind, count=0):
    """Returns the menu after so many changes: the number, the properties and the children of each item."""
    def item(number, label, children=(), **more):
        properties = {"label": GLib.Variant("s", label)}
        if children:
            properties["children-display"] = GLib.Variant("s", "submenu")
        properties.update({key.replace("_", "-"): value for key, value in more.items()})
        return GLib.Variant("(ia{sv}av)", (number, properties, list(children)))

    ticked = {"toggle_type": GLib.Variant("s", "checkmark"), "toggle_state": GLib.Variant("i", 1)}
    if kind == "huge":
        children = [item(n, f"Item {n} " + "x" * 300) for n in range(1, 5001)]
    elif kind == "deep":
        children = [item(15, "The end")]
        for number in range(14, 0, -1):
            children = [item(number, f"Level {number}", children)]
    elif kind == "empty":
        children = []
    elif kind == "crowded":
        children = [item(n, f"Item {n}") for n in range(1 + count % 2, 10000)]
    elif kind == "twice":
        children = [item(1, "One"), item(2, "Two", [] if count else [item(1, "One again")])]
    elif kind == "underscores":
        children = [item(1, "_" * 1000000), item(2, "Next")]
    elif kind == "wide":
        children = [item(1, "\ufdfd" * 60), item(2, "Z" + "\u0301\u0323\u0330" * 70)]
    elif kind == "swapped":
        children = [item(1, ("Safe", "Quit")[count % 2]), item(2, ("Quit", "Safe")[count % 2]), item(3, f"Turn {count}")]
    elif kind == "looped":
        children = [item(1, "One", [item(2, "Two", [item(1, "One again", [item(2, "Two again")])])])]
    else:
        children = [item(1, "_Open <b>it</b>"), item(2, "Grey", enabled=GLib.Variant("b", False)),
                    item(3, "", type=GLib.Variant("s", "separator")), item(4, "Ticked", **ticked),
                    item(5, "More", [item(6, "Inner"), item(7, "Deeper", [item(8, "Deepest")])]),
                    item(9, "Not seen", visible=GLib.Variant("b", False)), item(10, "Quit")]
    return item(0, "", children)


class Program:
    def __init__(self, name, log, options):
        self.name, self.log, self.options, self.count = name, log, options, 0
        self.bus = Gio.DBusConnection.new_for_address_sync(
            os.environ["DBUS_SESSION_BUS_ADDRESS"], Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT
            | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        self.teller = Gio.bus_get_sync(Gio.BusType.SESSION, None) if options.get("apart") == "yes" else self.bus
        if options.get("claims") == "yes":
            self.bus.signal_subscribe("org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged", None, None,
                                      Gio.DBusSignalFlags.NONE, self.claim)
        self.paths = ["/StatusNotifierItem", *(f"/Icon{number}" for number in range(1, int(options.get("icons", 1))))]
        menu = re.sub(r'<arg type="[^"]*" direction="out"/>', "", MENU) if options.get("menu") == "wordless" else MENU
        for path, text in (*((path, ITEM) for path in self.paths), ("/Menu", menu)):
            self.bus.register_object(path, Gio.DBusNodeInfo.new_for_xml(text).interfaces[0], self.called, self.value, None)
        # Also when the bar is started again.
        Gio.bus_watch_name_on_connection(self.bus, "org.kde.StatusNotifierWatcher", Gio.BusNameWatcherFlags.NONE,
                                         lambda *_: self.register(), None)

        if "changes" in options:
            GLib.timeout_add(int(options["changes"]), self.change)
        if options.get("menu") == "swapped":
            GLib.timeout_add(100, self.swap)

    def register(self):
        for path in self.paths:
            self.tell(self.bus.get_unique_name() + path if self.teller != self.bus else path)

    def tell(self, name):
        self.teller.call("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher",
                         "RegisterStatusNotifierItem", GLib.Variant("(s)", (name,)), None, Gio.DBusCallFlags.NONE, -1,
                         None, None)

    def claim(self, _bus, _sender, _path, _interface, _signal, values):
        name, _, now = values.unpack()
        if now and name.startswith(":") and name != self.bus.get_unique_name():
            for number in range(4):
                self.tell(f"{name}/None{number}")

    def write(self, line):
        with open(self.log, "a", encoding="utf-8") as file:
            file.write(line + "\n")

    def called(self, _bus, _sender, _path, _interface, method, values, answer):
        kind, values = self.options.get("menu", "usual"), values.unpack()
        if method in ("GetLayout", "AboutToShow"):
            if kind == "silent":
                return
            if kind == "wordless":
                answer.return_value(None)
                return
            answer.return_value(GLib.Variant("(b)", (False,)) if method == "AboutToShow"
                                else GLib.Variant.new_tuple(GLib.Variant("u", 1), self.level(kind, values[0])))
            return
        if method == "Activate" and self.options.get("idle") == "yes":
            GLib.timeout_add(int(self.options.get("late", 0)), lambda: answer.return_dbus_error(
                "org.freedesktop.DBus.Error.UnknownMethod", "There is no such method"))
            return
        if method != "Event" or values[1] == "clicked":
            self.write(" ".join(map(str, [method, *(values[:1] if method == "Event" else values)])))
        answer.return_value(None)

    def level(self, kind, number):
        """Returns the menu of an item, itself the first time that its number comes."""
        waiting = [layout(kind, self.count)]
        for one in waiting:
            if one.get_child_value(0).get_int32() == number:
                return one
            children = one.get_child_value(2)
            waiting += [children.get_child_value(place).get_variant() for place in range(children.n_children())]
        return waiting[0]

    def value(self, _bus, _sender, _path, _interface, name):
        given = self.options.get
        picture = given("picture")
        drawn = [pixels(picture, side, given("sizes") == "false") for side in (22, 48)] if picture else []
        side, more = int(given("side", 0)), "x" * int(given("long", 0))
        if name == "IconPixmap" and side:
            points = GLib.Variant.new_from_bytes(GLib.VariantType("ay"), GLib.Bytes.new(bytes([255, 200, 30,
                                                 self.count % 256]) * side * side), True)
            return GLib.Variant.new_array(None, [GLib.Variant.new_tuple(*(GLib.Variant("i", side),) * 2, points)])
        return {
            "Category": lambda: GLib.Variant("s", "ApplicationStatus"),
            "Id": lambda: GLib.Variant("s", self.name + more),
            "Title": lambda: GLib.Variant("s", given("title", "") + (str(self.count) if self.count else "") + more),
            "Status": lambda: GLib.Variant("s", "normal" if "Menu" in _path else given("status", "Active")),
            "IconName": lambda: GLib.Variant("s", given("icon", "") + more),
            "OverlayIconName": lambda: GLib.Variant("s", given("overlay", "")),
            "IconThemePath": lambda: GLib.Variant("as", []) if "Menu" in _path else GLib.Variant("s", given("folder", "")),
            "IconPixmap": lambda: GLib.Variant("a(iiay)", drawn),
            "ToolTip": lambda: GLib.Variant("(sa(iiay)ss)", ("", [], given("tooltip", ""), "")),
            "ItemIsMenu": lambda: GLib.Variant("b", given("onlymenu") == "yes"),
            "Menu": lambda: GLib.Variant("o", "/Menu" if given("menu") != "none" else "/NO_DBUSMENU"),
            "Version": lambda: GLib.Variant("u", 3),
            "TextDirection": lambda: GLib.Variant("s", "ltr"),
        }[name]()

    def change(self):
        self.count += 1
        for signal in ("NewTitle", "NewIcon"):
            self.bus.emit_signal(None, "/StatusNotifierItem", "org.kde.StatusNotifierItem", signal, None)
        self.bus.emit_signal(None, "/Menu", "com.canonical.dbusmenu", "LayoutUpdated", GLib.Variant("(ui)", (self.count, 0)))
        return True

    def swap(self):
        if not os.path.exists(self.log + ".go"):
            return True
        return bool(self.change()) and False


def watch(program):
    """Is the service that such icons are told to, as another desktop has one."""
    values = {"RegisteredStatusNotifierItems": GLib.Variant("as", [program.bus.get_unique_name() + "/StatusNotifierItem"]),
              "IsStatusNotifierHostRegistered": GLib.Variant("b", True), "ProtocolVersion": GLib.Variant("i", 0)}
    program.bus.register_object("/StatusNotifierWatcher", Gio.DBusNodeInfo.new_for_xml(WATCHER).interfaces[0],
                                lambda *call: call[-1].return_value(None), lambda *asked: values[asked[-1]], None)
    Gio.bus_own_name_on_connection(program.bus, "org.kde.StatusNotifierWatcher", Gio.BusNameOwnerFlags.NONE, None, None)


def main(name, log, *given):
    options = dict(one.split("=", 1) for one in given)
    if "draw" in options:
        draw(options["picture"], 64).write_to_png(options["draw"])
        return
    if "hides" in options:
        # What is not to be dumped cannot be looked into by others either.
        control, dumpable = ctypes.CDLL(None).prctl, 4
        control(dumpable, 0, 0, 0, 0)
        GLib.timeout_add(int(options["hides"]), lambda: bool(control(dumpable, 1, 0, 0, 0)))
    programs = [Program(name, log, options)]
    if "watcher" in options:
        watch(programs[0])
    many = int(options.get("flood", 0))
    if many:
        GLib.timeout_add(1, programs[0].change)

        def turn():
            if len(programs) > many:
                programs.pop(1).bus.close_sync(None)
            programs.append(Program(f"{name}-{GLib.random_int()}", log, options))
            return True
        GLib.timeout_add(10, turn)
    GLib.MainLoop().run()


if __name__ == "__main__":
    main(*sys.argv[1:])
