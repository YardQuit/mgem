#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session the full screen: of the whole screen, and within the frame of a window. Runs inside a
# session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives it "type". The parts do not
# depend on each other and can run in sessions side by side:
#   fullscreen.sh asks strip|grid    a program that asks for it by itself, where windows are laid out
#   fullscreen.sh desktop            the same on a desktop, and the key for full screen in the window
#   fullscreen.sh keys               both keys, one after the other, in every mode
#   fullscreen.sh hint               the words that tell which key ends the full screen
#   fullscreen.sh moves              a change of mode, of workspace, of place and size in the middle
#   fullscreen.sh maximized          full size, by a program and by the box in the title
#   fullscreen.sh stacks             a window in a stack
#   fullscreen.sh screens            a program that names the screen it wants
#   fullscreen.sh games              games have the whole screen
#   fullscreen.sh menu               the two in the View menu
#   fullscreen.sh browser NAME       a real browser, chromium-browser or firefox, if there is one
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export XDG_CURRENT_DESKTOP=MGEM:Hyprland

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.5}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.4}"; }
to() { act "focus({ window = 'title:^$1\$' })" 0.2; }
mode() { mgem mode "$1"; sleep 0.8; }
picture() { grim "/mgem/.project/tools/check/tmp-full-$1.png" 2> /dev/null; }
of() { hyprctl -j clients | jq -c --arg name "$1" "[.[] | select(.title == \$name or .class == \$name)][0] | $2"; }
place() { of "$1" '.at + .size | map(tostring) | join(" ")' | tr -d '"'; }
# "0 2" is a window in its place whose program has been told of a full screen.
state() { of "$1" '"\(.fullscreen) \(.fullscreenClient)"' | tr -d '"'; }
whole() { type -M logo -k F11 -m logo; sleep 0.8; }
within() { type -M logo -M shift -k F11 -m shift -m logo; sleep 0.8; }

# A player that asks for the full screen itself with F11 and leaves it with Escape or F11, and for full size with m.
# With e it leaves and asks for full size 50 ms later, as some do that were told of it. At a signal it asks for the
# screen named in /tmp/screen.
# What it believes and the size it has are in a file named after it.
cat > /tmp/player.py <<'PY'
import sys, gi
gi.require_version("Gdk", "4.0")
gi.require_version("Gtk", "4.0")
from gi.repository import Gdk, GLib, Gtk
import signal
GLib.set_prgname(sys.argv[2] if len(sys.argv) > 2 else "player")
Gtk.init()
window = Gtk.Window(title=sys.argv[1], default_width=500, default_height=300)
large = False
def told(*_):
    state = "full" if window.is_fullscreen() else "window"
    with open("/tmp/" + sys.argv[1], "w") as file:
        file.write(state)
def key(_, value, *__):
    global large
    if value == Gdk.KEY_F11:
        window.unfullscreen() if window.is_fullscreen() else window.fullscreen()
    elif value == Gdk.KEY_Escape:
        window.unfullscreen()
    elif value == Gdk.KEY_e:
        window.unfullscreen()
        GLib.timeout_add(50, window.maximize)
    elif value == Gdk.KEY_m:
        # Hyprland tells every program that it is maximized, so it keeps count itself.
        large = not large
        window.maximize() if large else window.unmaximize()
def go_to(*_):
    with open("/tmp/screen") as file:
        name = file.read().strip()
    for monitor in Gdk.Display.get_default().get_monitors():
        if monitor.get_connector() == name:
            window.fullscreen_on_monitor(monitor)
    return True
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, go_to)
keys = Gtk.EventControllerKey()
keys.connect("key-pressed", key)
window.add_controller(keys)
window.connect("notify::fullscreened", told)
if "at-once" in sys.argv:
    window.fullscreen()
window.present()
told()
GLib.MainLoop().run()
PY
play() { act "exec_cmd('python3 /tmp/player.py $*')" 1.3; }
believes() { cat "/tmp/$1"; }
press() { type -k "$1"; sleep 0.7; }
# Both: what Hyprland has, what the program believes, and the place.
all() { echo "$(state "$1") $(believes "$1") $(place "$1")"; }

asks() {
    act "focus({ workspace = $([ "$1" = strip ] && echo 2 || echo 3) })"
    play film; play other; to film
    local at; at="$(place film)"
    picture "$1-before"
    press F11
    check "it is in full screen within its frame" "$(all film)" "0 2 full $at"
    check "the others stay where they are, and there is a menu bar" "$(state other) $(hyprctl -j monitors | jq -c '.[0].reserved')" "0 0 [0,28,0,0]"
    picture "$1-full"
    press Escape
    check "it leaves it by itself" "$(all film)" "0 0 window $at"
    press F11; press F11
    check "with the key it went in by too" "$(all film)" "0 0 window $at"
    press F11; press e
    check "asking for full size as it leaves gives none" "$(all film)" "0 0 window $at"
    press m
    check "but the next time it does" "$(state film)" "1 1"
    press m
    check "until it has enough of that" "$(all film)" "0 0 window $at"
    press F11; to other; press F11
    check "two can have it at once" "$(state film) $(state other)" "0 2 0 2"
    act "window.close({ window = 'title:^other\$' })" 0.8; to film
    check "one closes, and the other has its room" "$(state film)" "0 2"
    press Escape
    check "and leaves it" "$(state film) $(believes film)" "0 0 window"
    play early player at-once
    check "one that opens in full screen is in its frame" "$(state early) $(of early .floating)" "0 2 false"
    press Escape
    check "and leaves it too" "$(state early) $(believes early)" "0 0 window"
    type -M logo -k g -m logo; sleep 0.6; at="$(place early)"
    press F11
    check "so does one that floats" "$(all early)" "0 2 full $at"
    hyprctl reload > /dev/null; sleep 1
    check "it is as it was after a reload" "$(all early)" "0 2 full $at"
    press Escape
    check "and can be left then" "$(all early)" "0 0 window $at"
}

desktop() {
    play film
    local at; at="$(place film)"
    press F11
    check "what a program asks for is the whole screen" "$(all film)" "2 2 full 0 0 1280 720"
    press Escape
    check "until it leaves it" "$(all film)" "0 0 window $at"
    picture desktop-before
    within
    check "in the window, it stays in its place" "$(all film)" "0 2 full $at"
    picture desktop-within
    within
    check "the same key ends it" "$(all film)" "0 0 window $at"
    within; press Escape
    check "and so does the program" "$(all film)" "0 0 window $at"
    press F11
    check "which has the whole screen again when it asks" "$(state film)" "2 2"
    within
    check "from there the key puts it in its window" "$(all film)" "0 2 full $at"
    press F11
    check "which it leaves" "$(all film)" "0 0 window $at"
    act "exec_cmd('kitty --title plain')" 1; at="$(place plain)"
    within
    check "a program that does not care is as it was" "$(place plain)" "$at"
    whole
    check "and can have the whole screen" "$(place plain)" "0 0 1280 720"
    whole; within
    check "and be put back" "$(state plain) $(place plain)" "0 0 $at"
}

keys() {
    play film
    local one at
    for one in desktop strip grid; do
        mode "$one"; at="$(place film)"
        whole
        check "the whole screen, $one" "$(all film)" "2 2 full 0 0 1280 720"
        whole
        check "and back" "$(all film)" "0 0 window $at"
        within; whole
        check "from its window to the whole screen, $one" "$(all film)" "2 2 full 0 0 1280 720"
        whole
        check "and back into its window" "$(all film)" "0 2 full $at"
        whole; press Escape
        check "the program leaves the whole screen, $one" "$(all film)" "0 0 window $at"
        within; whole; press Escape
        check "and all of it when it was in its window before" "$(all film)" "0 0 window $at"
        press F11; press F11
        check "after which it is as at first" "$(all film)" "0 0 window $at"
    done
    type -M logo -k z -m logo; sleep 0.8
    check "Super+Z does the same as Super+F11" "$(all film)" "2 2 full 0 0 1280 720"
    type -M logo -k z -m logo; sleep 0.8; type -M logo -M shift -k z -m shift -m logo; sleep 0.8
    check "and Super+Shift+Z as Super+Shift+F11" "$(all film)" "0 2 full $at"
    within
    check "and one ends what the other began" "$(all film)" "0 0 window $at"
    check "nothing is left on the window" "$(of film '.tags | map(select(startswith("mgem-whole")))') $(hyprctl getprop 'title:^film$' sync_fullscreen)" "[] false"
    # A pinned one cannot have the whole screen.
    mode desktop; act 'window.pin()'
    at="$(place film)"; whole
    check "a pinned one stays as it is" "$(of film .pinned) $(all film)" "true 0 0 window $at"
    check "and has nothing left on it" "$(of film '.tags | map(select(startswith("mgem-whole")))')" "[]"
}

hint() {
    hinted() { hyprctl -j layers | grep -c '"namespace": "mgem-full-screen"'; }
    play film; play other; to film
    whole; picture hint
    check "the key that ends it is told" "$(hinted) $(all film)" "1 2 2 full 0 0 1280 720"
    point 640 40; click; press F11
    check "a click and a key go through it to the program" "$(believes film)" window
    check "and with the full screen it goes" "$(hinted)" 0
    whole; whole
    check "it goes when the key is pressed again" "$(hinted)" 0
    whole; sleep 3
    check "and after three seconds" "$(hinted) $(state film)" "0 2 2"
    whole; whole; act "window.close()" 0.6
    check "it goes with the window" "$(hinted) $(of film .title)" "0 null"
    to other; within
    check "it is not there for full screen in the window" "$(hinted) $(state other)" "0 0 2"
    within; mode desktop; press F11
    check "nor when a program went there by itself" "$(hinted) $(state other)" "0 2 2"
    press F11
    mkdir -p ~/.config/mgem; echo '{ "keys": { "whole_screen": [] } }' > ~/.config/mgem/shortcuts.json; sleep 1.2
    lua "mgem.fullscreen.whole()"
    check "without a key nothing is said" "$(hinted) $(state other)" "0 2 2"
}

moves() {
    play film; within
    mode strip
    check "it stays full screen in its frame in a strip" "$(state film) $(believes film) $(of film .floating)" "0 2 full false"
    mode grid
    check "and in a grid" "$(state film) $(believes film)" "0 2 full"
    press Escape
    check "where the program leaves it" "$(state film) $(believes film)" "0 0 window"
    press F11; mode desktop
    check "asked for in a grid, it stays on a desktop" "$(state film) $(believes film) $(of film .floating)" "0 2 full true"
    act 'window.fullscreen({ mode = "maximized" })' 0.8
    check "the full box makes it larger, still in its frame" "$(state film) $(believes film) $(place film)" "1 2 full 1 57 1278 645"
    act 'window.fullscreen({ mode = "maximized" })' 0.8
    act 'window.resize({ x = 600, y = 400 })'; act 'window.move({ x = 200, y = 100 })'
    check "it is moved and gets another size" "$(all film)" "0 2 full 200 100 600 400"
    check "also an exact one" "$(mgem size 1000x500) $(state film) $(of film .size)" "1000x500 0 2 [1000,500]"
    press Escape
    check "and leaves it" "$(state film) $(believes film)" "0 0 window"
    press F11
    act 'window.move({ workspace = 2 })' 0.8
    check "one with the whole screen is in its frame in a strip, or as it was" "$(of film .fullscreen)" 0
    press Escape; press F11
    check "where it can ask again" "$(state film) $(believes film)" "0 2 full"
    act 'window.move({ workspace = 3 })' 0.8
    check "from a strip to a grid it stays" "$(state film) $(believes film)" "0 2 full"
    act 'window.move({ workspace = 1 })' 0.8
    check "and to a desktop" "$(state film) $(believes film)" "0 2 full"
    press F11
    check "which it leaves" "$(state film) $(believes film)" "0 0 window"
    act 'window.move({ workspace = 2 })' 0.8; whole
    check "the whole screen in a strip" "$(state film)" "2 2"
    act 'window.move({ workspace = 3 })' 0.8
    check "goes along to another workspace" "$(state film) $(believes film)" "2 2 full"
    mode desktop
    check "and ends when the windows are laid out in another way" "$(state film) $(believes film)" "0 0 window"
    press F11
    check "a desktop is as ever" "$(state film) $(believes film)" "2 2 full"
    press F11
    check "in and out" "$(state film) $(believes film)" "0 0 window"
}

maximized() {
    local one at
    play film; play other; to film
    for one in desktop strip grid; do
        mode "$one"; at="$(place film)"
        press m
        check "a program has itself at full size, $one" "$(state film)" "1 1"
        press m
        check "and back" "$(all film)" "0 0 window $at"
        act 'window.fullscreen({ mode = "maximized" })' 0.8
        check "the full box tells it, $one" "$(state film)" "1 1"
        press F11
        [ "$one" = desktop ] || check "full screen from there is in the frame" "$(state film) $(believes film)" "1 2 full"
        press F11
        check "and leads back to full size" "$(state film)" "1 1"
        whole; whole
        check "so does the whole screen" "$(state film)" "1 1"
        press m
        check "and that ends too" "$(all film)" "0 0 window $at"
    done
}

stacks() {
    act 'focus({ workspace = 2 })'
    play film; play other; to other
    type -M logo -M alt -k Left -m alt -m logo; sleep 0.8
    check "two in a stack" "$(of film '.grouped | length')" 2
    local at; at="$(place other)"
    press F11
    check "it is in full screen in its frame" "$(all other)" "0 2 full $at"
    type -M alt -k l -m alt; sleep 0.8
    check "the next one stands in the same place" "$(of film .fullscreen) $(place film)" "0 $at"
    local step
    for step in film other; do
        to "$step"; press Escape
        [ "$(believes "$step")" = full ] && press Escape
        check "$step can be brought out of it" "$(state "$step") $(believes "$step")" "0 0 window"
    done
    type -M logo -k s -m logo; sleep 0.8; to other
    press F11; type -M logo -M alt -k Left -m alt -m logo; sleep 0.8
    [ "$(of other '.grouped | length')" = 2 ] || { type -M logo -M alt -k Right -m alt -m logo; sleep 0.8; }
    check "one that comes to a stack in full screen is still in it" "$(of film '.grouped | length') $(state other) $(believes other)" "2 0 2 full"
    press Escape
    check "and leaves it there" "$(state other) $(believes other)" "0 0 window"
    press F11; type -M logo -k s -m logo; sleep 0.8
    to other; press Escape; to film; press Escape
    check "taken apart, neither is stuck" "$(state film) $(believes film) $(state other) $(believes other)" "0 0 window 0 0 window"
}

screens() {
    hyprctl output create headless OTHER > /dev/null; sleep 1
    lua "hl.monitor({ output = 'OTHER', mode = '1280x720@60', position = '1280x0', scale = 1 })" 1
    local first there
    first="$(hyprctl -j monitors | jq -r '.[] | select(.name != "OTHER") | .name')"
    act "focus({ monitor = '$first' })"
    ask() { echo "$2" > /tmp/screen; kill -USR1 "$(of "$1" .pid)"; sleep 0.8; }
    leave() { to "$1"; press Escape; }
    where() { echo "$(of "$1" .workspace.name | tr -d '"') $(state "$1")"; }
    in_view() { hyprctl -j activeworkspace | jq -r .name; }
    there="$(hyprctl -j monitors | jq -r '.[] | select(.name == "OTHER") | .activeWorkspace.name')"

    # It is open on a desktop first, so that the rule comes to it later.
    act 'focus({ workspace = 1 })'; play film; act 'window.move({ workspace = 2 })' 0.8
    act 'focus({ workspace = 3 })'
    ask film "$first"
    check "one in a strip out of sight stays there" "$(where film), $(in_view)" "2 0 2, 3"
    leave film; act 'focus({ workspace = 3 })'
    ask film OTHER
    check "also when it names the other screen" "$(where film), $(in_view)" "2 0 2, 3"
    leave film; mode desktop
    ask film OTHER
    check "with its workspace a desktop it goes to that screen" "$(where film)" "$there 2 2"
    leave film; act "window.move({ workspace = 2 })" 0.8; act 'focus({ workspace = 2 })'; mode strip
    ask film OTHER
    check "and no longer once that is a strip again" "$(where film)" "2 0 2"
    leave film; act 'window.move({ workspace = 1 })' 0.8
    ask film OTHER
    check "moved to a desktop it goes there" "$(where film)" "$there 2 2"
    leave film
    act 'focus({ workspace = 2 })'; play game steam_app_220
    ask game OTHER
    check "a game goes to the screen that it names" "$(of game .workspace.name)" "\"$there\""
}

games() {
    act 'focus({ workspace = 2 })'
    play game steam_app_220; press F11
    check "a game of Steam has the whole screen" "$(state game) $(place game)" "2 2 0 0 1280 720"
    press Escape
    check "and leaves it" "$(state game) $(believes game)" "0 0 window"
    play nested gamescope; press F11
    check "so has gamescope" "$(state nested)" "2 2"
    press F11
    lua "hl.window_rule({ name = 'says-game', match = { title = '^said\$' }, content = 'game' })"
    play said; press F11
    check "and what says that it is a game" "$(state said)" "2 2"
    press F11
    check "which it leaves" "$(state said)" "0 0"
    play film; press F11
    check "anything else is in its frame" "$(state film)" "0 2"
}

menu() {
    act 'focus({ workspace = 2 })'; play film; play other; to film
    # The menu that hangs from View, and its lines by their places.
    view() { point 130 13; click; sleep 0.5; [ -z "${2:-}" ] || picture "$2"; point 200 "$1"; click; sleep 0.8; }
    local at; at="$(place film)"
    view 315
    check "the menu has the program in full screen in its frame" "$(all film)" "0 2 full $at"
    view 293 menu-within
    check "and gives it the whole screen" "$(state film)" "2 2"
    whole
    check "which goes back" "$(all film)" "0 2 full $at"
    view 315
    check "the menu ends it too" "$(all film)" "0 0 window $at"
}

browser() {
    local name="$1"
    command -v "$name" > /dev/null || { echo "There is no $name here."; exit 0; }
    cat > /tmp/page.html <<'PAGE'
<!doctype html><title>page</title><body style="background: #ff00ff; margin: 0">
<script>
const tell = () => document.title = `${innerWidth}x${innerHeight} ${document.fullscreenElement ? "full" : "page"}`;
addEventListener("resize", tell); addEventListener("fullscreenchange", tell); tell();
addEventListener("keydown", event => { if (event.key === "v") document.body.requestFullscreen(); });
</script>
PAGE
    local options=(--no-sandbox --test-type --ozone-platform=wayland --no-first-run --user-data-dir=/tmp/browser)
    [ "$name" != firefox ] || options=(--no-remote --profile /tmp/browser)
    mkdir -p /tmp/browser
    act 'focus({ workspace = 2 })'
    act "exec_cmd('$name ${options[*]} file:///tmp/page.html')" 7
    local address one at
    address="$(hyprctl -j clients | jq -r '.[] | select(.title | test("(page|full)")) | .address')"
    of_page() { hyprctl -j clients | jq -r --arg address "$address" ".[] | select(.address == \$address) | $1"; }
    page() { of_page '"\(.fullscreen) \(.fullscreenClient) \(.title | split(" ")[:2] | join(" "))"'; }
    size() { of_page '.size | map(tostring) | join("x")'; }
    act "focus({ window = 'address:$address' })"
    # A click, since some take no key before one.
    for one in strip grid; do
        mode "$one"; at="$(of_page '.at + .size | tostring')"
        point 640 500; click; sleep 0.5
        picture "$name-$one-before"
        press F11; sleep 1
        check "$name fills its frame, $one" "$(page), $(of_page '.at + .size | tostring')" "0 2 $(size) page, $at"
        picture "$name-$one-full"
        press F11; sleep 1
        check "and has its toolbars back" "$(page | cut -d' ' -f1,2)" "0 0"
        type v; sleep 1.5
        check "a page asks for it, as a video does" "$(page)" "0 2 $(size) full"
        press Escape; sleep 1
        check "and leaves it" "$(page | cut -d' ' -f1,2,4)" "0 0 page"
    done
    mode desktop
    press F11; sleep 1
    check "$name has the whole screen on a desktop" "$(page)" "2 2 1280x720 page"
    press F11; sleep 1
    picture "$name-desktop-before"
    within; sleep 1
    check "in its window by the key" "$(page)" "0 2 $(size) page"
    picture "$name-desktop-within"
    # Hyprland draws no more of a window for a recording than its screen has pixels.
    hyprctl output create headless BIG > /dev/null; sleep 1
    lua "hl.monitor({ output = 'BIG', mode = '2560x1440@60', position = '1280x0', scale = 1 })" 1
    act "window.move({ monitor = 'BIG', window = 'address:$address' })" 1
    check "it stays so on another screen" "$(page)" "0 2 $(size) page"
    check "with an exact size" "$(mgem size 1920x1080; sleep 1; page)" $'1920x1080\n0 2 1920x1080 page'
    timeout 5 grim -T "$(of_page .stableId)" -t ppm - | python3 -c '
import sys
data = sys.stdin.buffer.read()
size = data.split(maxsplit=3)[1:3]
width, height = map(int, size)
points = data[-width * height * 3:]
print(width, height, sum(points[at:at + 3] == b"\xff\x00\xff" for at in range(0, len(points), 3)))' > /tmp/recorded
    check "a recording of it has the page alone, in every pixel" "$(cat /tmp/recorded)" "1920 1080 $((1920 * 1080))"
    press F11; sleep 1
    check "and F11 ends it" "$(page | cut -d' ' -f1,2)" "0 0"
}

case "${1:-}" in
    asks | desktop | keys | hint | moves | maximized | stacks | screens | games | menu | browser) "$@" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
