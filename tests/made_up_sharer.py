#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Shares the screen by the desktop portal, as a program for calls does, and tells what it sees.

    made_up_sharer.py NAME [OPTION=VALUE...]

    app=ID       it says that this is its ID, for which there has to be a .desktop file
    types=3      what it asks for: 1 a screen, 2 a window, 3 either
    cursor=2     whether the pointer is to be in the pictures, 1 for not
    persist=2    it wants to share the same again without a question
    token=FILE   has the token to begin with, and is where the new one goes

It writes a line for each thing that happens to standard output: the number of each answer, the size of the pictures, and
when it is told that the sharing is closed. On SIGUSR1 it saves the last picture as /tmp/NAME.png. On SIGTERM it ends the
sharing as a program should.
"""
import signal
import sys
import time

import cairo
import gi

gi.require_version("Gst", "1.0")
from gi.repository import Gio, GLib, Gst  # noqa: E402

PATH = "/org/freedesktop/portal/desktop"
PORTAL = "org.freedesktop.portal."
name = sys.argv[1]
given = {"types": "3"} | dict(one.split("=", 1) for one in sys.argv[2:])
Gst.init(None)
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
own = bus.get_unique_name()[1:].replace(".", "_")
session = f"{PATH}/session/{own}/shared"
loop = GLib.MainLoop()
last = size = play = None


def say(*words):
    print(*words, flush=True)


def call(member, arguments, interface=PORTAL + "ScreenCast", path=PATH):
    return bus.call_sync(PORTAL + "Desktop", path, interface, member, arguments, None, Gio.DBusCallFlags.NONE, 60000, None)


def ask(member, kind, before, options):
    """Makes a request and returns what it is answered with. The program ends where that is no success."""
    answer = []
    inner = GLib.MainLoop()

    def told(*signal_):
        answer.extend(signal_[5].unpack())
        inner.quit()
    watch = bus.signal_subscribe(PORTAL + "Desktop", PORTAL + "Request", "Response", f"{PATH}/request/{own}/{member}", None,
                                 Gio.DBusSignalFlags.NONE, told)
    call(member, GLib.Variant(kind, (*before, dict(options, handle_token=GLib.Variant("s", member)))))
    inner.run()
    bus.signal_unsubscribe(watch)
    say(member, answer[0])
    if answer[0]:
        sys.exit()
    return answer[1]


def came(sink):
    global last, size
    sample = sink.emit("pull-sample")
    form = sample.get_caps().get_structure(0)
    wide = (form.get_value("width"), form.get_value("height"))
    if wide != size:
        say("pictures of", *wide)
    size, last = wide, (sample, time.monotonic())
    return Gst.FlowReturn.OK


def save(*_):
    if last:
        buffer = last[0].get_buffer()
        data = bytearray(buffer.extract_dup(0, buffer.get_size()))
        cairo.ImageSurface.create_for_data(data, cairo.Format.RGB24, *size, size[0] * 4).write_to_png(f"/tmp/{name}.png")
    say("saved" if last else "has no picture")
    return True


def leave(*_):
    if play:
        play.set_state(Gst.State.NULL)
    call("Close", None, PORTAL + "Session", session)
    GLib.timeout_add(300, loop.quit)
    return False


def closed(*_):
    say("closed")
    if play:
        play.set_state(Gst.State.NULL)


if "app" in given:
    call("Register", GLib.Variant("(sa{sv})", (given["app"], {})), "org.freedesktop.host.portal.Registry")
ask("CreateSession", "(a{sv})", (), {"session_handle_token": GLib.Variant("s", "shared")})
bus.signal_subscribe(PORTAL + "Desktop", PORTAL + "Session", "Closed", session, None, Gio.DBusSignalFlags.NONE, closed)
wishes = {option: GLib.Variant("u", int(given[key])) for key, option in
          (("types", "types"), ("cursor", "cursor_mode"), ("persist", "persist_mode")) if key in given}
if "token" in given:
    try:
        with open(given["token"], encoding="ascii") as file:
            wishes["restore_token"] = GLib.Variant("s", file.read().strip())
    except FileNotFoundError:
        pass
ask("SelectSources", "(oa{sv})", (session,), wishes)
result = ask("Start", "(osa{sv})", (session, ""), {})
if "token" in given and "restore_token" in result:
    with open(given["token"], "w", encoding="ascii") as file:
        file.write(result["restore_token"])
remote, files = bus.call_with_unix_fd_list_sync(
    PORTAL + "Desktop", PATH, PORTAL + "ScreenCast", "OpenPipeWireRemote", GLib.Variant("(oa{sv})", (session, {})), None,
    Gio.DBusCallFlags.NONE, 10000, None, None)
play = Gst.parse_launch(
    f"pipewiresrc fd={files.get(remote.unpack()[0])} path={result['streams'][0][0]} do-timestamp=true ! videoconvert ! "
    "video/x-raw,format=BGRx ! appsink name=sink emit-signals=true sync=false max-buffers=2 drop=true")
play.get_by_name("sink").connect("new-sample", came)
play.set_state(Gst.State.PLAYING)
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, save)
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, leave)
loop.run()
