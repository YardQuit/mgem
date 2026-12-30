#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A program that sends notices, for tests/notices.sh.

    made_up_notifier.py send [NAME=VALUE...]     sends one, prints its number, and with "stay=SECONDS" what it is told
    made_up_notifier.py close NUMBER             withdraws one
    made_up_notifier.py flood COUNT              sends so many and prints how many were taken
    made_up_notifier.py hostile                  sends what no program should
    made_up_notifier.py heavy SECONDS            sends and withdraws as much and as fast as it can
    made_up_notifier.py name SECONDS             takes the service itself and prints how many notices came

NAME is one of name, title, text, icon, replaces, wait, urgency, transient, resident, path, entry and actions, whose
value is "key:text,key:text".
"""
import sys
import time

from gi.repository import Gio, GLib

SERVICE = "org.freedesktop.Notifications"
PATH = "/org/freedesktop/Notifications"
bus = Gio.bus_get_sync(Gio.BusType.SESSION)


def call(method, values):
    return bus.call_sync(SERVICE, PATH, SERVICE, method, values, None, Gio.DBusCallFlags.NONE, 5000).unpack()


def notify(name="Mail", title="", text="", icon="", replaces=0, wait=-1, actions=(), hints=None):
    """Sends a notice and returns its number, or what the error is called."""
    given = GLib.Variant("(susssasa{sv}i)",
                         (name, int(replaces), icon, title, text, list(actions), hints or {}, int(wait)))
    try:
        return call("Notify", given)[0]
    except GLib.Error as error:
        return Gio.DBusError.get_remote_error(error)


def run(seconds):
    loop = GLib.MainLoop()
    GLib.timeout_add(int(float(seconds) * 1000), loop.quit)
    loop.run()


def send(*words):
    given = dict(word.split("=", 1) for word in words)
    hints = {}
    if "urgency" in given:
        hints["urgency"] = GLib.Variant("y", int(given.pop("urgency")))
    for name in ("transient", "resident"):
        if name in given:
            hints[name] = GLib.Variant("b", given.pop(name) == "yes")
    for name, hint in (("path", "image-path"), ("entry", "desktop-entry")):
        if name in given:
            hints[hint] = GLib.Variant("s", given.pop(name))
    pairs = [part for pair in given.pop("actions", "").split(",") if pair for part in pair.split(":")]
    stay = given.pop("stay", 0)

    def told(_bus, _sender, _path, _interface, signal, values):
        print(signal.replace("Notification", ""), *values.unpack(), flush=True)

    bus.signal_subscribe(None, SERVICE, None, PATH, None, Gio.DBusSignalFlags.NONE, told)
    print(notify(**given, actions=pairs, hints=hints), flush=True)
    if stay:
        run(stay)


def flood(count):
    answers = [notify(name=f"Flood {i}", title=f"Notice {i}", text="x" * 5000) for i in range(int(count))]
    print(sum(isinstance(answer, int) for answer in answers))


def picture(width, height, stride, alpha, bits, channels, data):
    # A list of bytes is made one by one from a tuple, which takes half a minute for a large one.
    points = GLib.Variant.new_from_bytes(GLib.VariantType("ay"), GLib.Bytes(data), True)
    numbers = GLib.Variant("(iiibii)", (width, height, stride, alpha, bits, channels))
    return GLib.Variant.new_tuple(*(numbers.get_child_value(i) for i in range(6)), points)


def hostile():
    notify(name="Markup", title="<b>bold</b><img src='http://127.0.0.1:9/x.png'>",
           text="<a href='file:///etc/passwd'>link</a> &amp; <script>x</script>")
    notify(name="Turned", title="\u202egnp.exe\u202c \u2066\u200b",
           text="e" + "\u0301" * 5000 + "\n" * 500 + "\x1b[31mred")
    notify(name="N" * 100000, title="T" * 1000000, text="t " * 1000000, actions=["a" * 5000, "A" * 5000] * 500)
    # A picture that is far smaller than it says ends some that show notices.
    for given in ((20000, 20000, 80000, True, 8, 4, b"rgba"), (-1, -1, -4, True, 8, 4, b"rgba"),
                  (0x7fffffff, 1, 0x7fffffff, True, 8, 4, b""),
                  (2, 2, 0, False, 8, 3, b"x" * 12), (1, 1, 8, True, 16, 4, b"x" * 8)):
        notify(name="Liar", title="Picture", hints={"image-data": picture(*given)})
    print(notify(name="Huge", title="Huge", hints={"image-data": picture(2000, 1000, 8000, True, 8, 4, bytes(8000000))}))
    print(notify(name="Vast", title="Vast", hints={"image-data": picture(2000, 2000, 8000, True, 8, 4, bytes(16000000))}))
    for path in ("/dev/zero", "/dev/stdin", "/proc/self/environ", "/etc/passwd", "/tmp/pipe.png",
                 "http://127.0.0.1:9/x.png", "../../x"):
        notify(name="Paths", title=path, hints={"image-path": GLib.Variant("s", path)})
    # Hints of types that nobody expects.
    print(notify(name="Types", title="Types", hints={
        "urgency": GLib.Variant("s", "2"), "image-data": GLib.Variant("i", 5), "image-path": GLib.Variant("ay", b"x"),
        "transient": GLib.Variant("a{sv}", {"a": GLib.Variant("v", GLib.Variant("i", 1))})}))
    for values in (GLib.Variant("(s)", ("x",)), None):
        try:
            call("Notify", values)
        except GLib.Error as error:
            print(Gio.DBusError.get_remote_error(error))


def heavy(seconds):
    """Says as much as it can to whoever shows notices, and waits for no answer."""
    actions = [text for i in range(4) for text in ("\x01" * 190 + str(i), '"' * 40)]
    given = GLib.Variant("(susssasa{sv}i)", ("Heavy", 0, "", "<" * 200, "<" * 2000, actions, {}, -1))
    end = time.monotonic() + float(seconds)
    after = 0
    while time.monotonic() < end:
        if time.monotonic() > after:
            after = time.monotonic() + 0.03
            cast("Notify", given)
        for _ in range(200):
            cast("CloseNotification", GLib.Variant("(u)", (1,)))
        bus.flush_sync()


def cast(method, values):
    message = Gio.DBusMessage.new_method_call(SERVICE, PATH, SERVICE, method)
    message.set_body(values)
    message.set_flags(Gio.DBusMessageFlags.NO_REPLY_EXPECTED)
    bus.send_message(message, Gio.DBusSendMessageFlags.NONE)


def name(seconds):
    interface = Gio.DBusNodeInfo.new_for_xml(f"""<node><interface name='{SERVICE}'><method name='Notify'>
        <arg type='s' direction='in'/><arg type='u' direction='in'/>
        <arg type='s' direction='in'/><arg type='s' direction='in'/><arg type='s' direction='in'/>
        <arg type='as' direction='in'/><arg type='a{{sv}}' direction='in'/><arg type='i' direction='in'/>
        <arg type='u' direction='out'/></method></interface></node>""").interfaces[0]
    came = []

    def called(_bus, _sender, _path, _interface, _method, values, answer):
        came.append(values)
        answer.return_value(GLib.Variant("(u)", (len(came),)))

    bus.register_object(PATH, interface, called)
    Gio.bus_own_name_on_connection(bus, SERVICE, Gio.BusNameOwnerFlags.NONE, None, None)
    run(seconds)
    print(len(came))


{"send": send, "flood": flood, "hostile": hostile, "heavy": heavy, "name": name,
 "close": lambda number: call("CloseNotification", GLib.Variant("(u)", (int(number),)))}[sys.argv[1]](*sys.argv[2:])
