#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the keyboard shortcuts and their window in a real MGEM session:
#   shortcuts.sh change    other keys for a shortcut, and keys that are taken
#   shortcuts.sh stop      ways to leave the change of one
#   shortcuts.sh add       a shortcut for a command
#   shortcuts.sh program   and one for a program
#   shortcuts.sh letters   the letters beside the arrows
#   shortcuts.sh several   a second key for a shortcut, and one deleted, then and after a new start
#   shortcuts.sh older     files from before a shortcut had a list of keys
#   shortcuts.sh dark      the one for light and dark mode, held down and beside an open Control Panel
#   shortcuts.sh files     what is written in the files by hand
#   shortcuts.sh tap       Super tapped alone, and what is no tap: other keys, two keyboards, the mouse, holding it
#   shortcuts.sh tapped    the same for the launcher, a program that takes all keys, a locked screen
#   shortcuts.sh recorded  a tap of Super recorded in the window
#   shortcuts.sh pages     Super+V and Super+Shift+V, and what programs and MGEM's windows get of them
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
saved=~/.config/mgem/shortcuts.json
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
picture() { grim "/mgem/.project/tools/check/tmp-$1.png" 2> /dev/null; }
# The keys that Hyprland has for a shortcut, as modifiers and key.
bound() { hyprctl -j binds | jq -r --arg name "mgem: $1" '.[] | select(.description == $name) | "\(.modmask) \(.key)"' | sort | paste -sd,; }
windows() { hyprctl -j clients | jq -r '.[].class' | sort | paste -sd,; }
super() { type -M logo -k "$1" -m logo; sleep 0.6; }
open() {
    mgem-shortcuts > /tmp/shortcuts.log 2>&1 & sleep 2.2
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-shortcuts") | .at | join(" ")')
}
at() { point $((x + $1)) $((y + $2)); click; sleep 0.3; }
# The button at the right: "Change..." or "Use it here".
main() { at 463 501; }
# Finds a shortcut by its words and chooses it.
choose() { type -M ctrl f -m ctrl; type -M ctrl a -m ctrl; type "$1" -k Return -k Return; sleep 0.3; }

# Holds Super, or the key $holder, for so many milliseconds, with what else "wtype" is told in the middle.
holder=Super_L
hold_super() {
    local half=$(($1 / 2)); shift
    wtype -s 200 -P $holder -M logo -s $half "$@" -s $half -m logo -p $holder -s 200
}
# Runs a command, which taps or not, and checks how often the shortcut for one tap of Super was used.
taps() {
    local words="$1" wanted="$2"; shift 2
    rm -f /tmp/taps; "$@"; [ -z "$other" ] || wait "$other"; other=; sleep 0.3
    check "$words" "$(cat /tmp/taps 2> /dev/null | wc -l)" "$wanted"
}
other=
# Holds Super for 300 ms while something else goes on, begun a little before.
beside() { "$@" & other=$!; hold_super 300; }
on_mouse() { WAYLAND_DISPLAY=wayland-0 "$@"; }
clicks() { for _ in 1 2 3 4 5 6 7 8; do on_mouse wlrctl pointer click "$1"; sleep 0.05; done; }
tap_command() {
    echo '{ "own": [{ "keys": ["SUPER"], "command": "echo tap >> /tmp/taps" },
        { "keys": ["SUPER + P"], "command": "echo other > /tmp/other" }] }' > $saved; sleep 1.2
}

case "$1" in
change)
    open
    choose "file window"; main
    super q
    check "keys that are taken do nothing while they are pressed" "$(windows)" mgem-shortcuts
    picture shortcuts-taken
    check "and are not given away unasked" "$(bound files) $(bound close)" "64 F 64 Q"
    main; sleep 0.8
    check "but may be" "$(bound files) $(bound close)" "64 Q "
    super q; sleep 1.5
    check "they do the new thing at once" "$(windows)" mgem-files,mgem-shortcuts
    super f; sleep 1
    check "and the old ones nothing" "$(windows)" mgem-files,mgem-shortcuts
    point $((x + 250)) $((y + 14)); click
    at 82 501; sleep 0.8
    check "\"Usual keys\" gives the usual ones back" "$(bound files) $(jq -c .keys $saved)" '64 F {"close":[]}'
    main; type e; sleep 0.3; picture shortcuts-typing
    check "a letter alone is not taken" "$(bound files)" "64 F"
    type -k Escape; sleep 0.3; super c; sleep 1
    check "after Escape the keys work as before" "$(windows)" mgem-control,mgem-files,mgem-shortcuts ;;
stop)
    open
    choose "file window"; main; type -k Escape; type -k F5; sleep 0.4; type -k F5; sleep 0.4
    check "after Escape no keys are taken" "$(bound files)" "64 F"
    main; super q; type -M ctrl f -m ctrl; type "zzz"; sleep 0.3; main; sleep 0.8
    check "nothing is given to one that is hidden" "$(bound files) $(bound close)" "64 F 64 Q"
    echo '{ "own": [{ "keys": "SUPER + J", "command": "alpha" }, { "keys": "SUPER + K", "command": "beta" }] }' > $saved; sleep 0.8
    other='{ "own": [{ "keys": "SUPER + K", "command": "beta" }] }'
    choose "alpha"; main; echo "$other" > $saved; sleep 0.5
    type -k F6; sleep 0.8; picture shortcuts-elsewhere
    check "nor to another that is in its place now" "$(cat $saved)" "$other"
    type -k Escape; type -M ctrl w -m ctrl; sleep 0.6
    check "the window can be closed by its key" "$(windows)" "" ;;
add)
    open
    choose "add a shortcut"; type -k Escape; sleep 0.3
    check "Escape goes back and not away" "$(windows)" mgem-shortcuts
    choose "add a shortcut"; type -M ctrl f -m ctrl; type "a command" -k Return -k Return; sleep 0.4
    type 'echo "it worked" > /tmp/worked' -k Return; sleep 0.4
    type -M logo -M shift -k y -m shift -m logo; sleep 0.8; picture shortcuts-own
    check "a command is kept" "$(jq -c '.own[]' $saved)" '{"keys":["SUPER + SHIFT + Y"],"command":"echo \"it worked\" > /tmp/worked"}'
    type -M logo -M shift -k y -m shift -m logo; sleep 0.5
    check "and run by its keys" "$(cat /tmp/worked)" "it worked" ;;
program)
    open
    choose "add a shortcut"; type -M ctrl f -m ctrl; type "control panel"; sleep 0.3; picture shortcuts-choose; type -k Return -k Return; sleep 0.4
    super p; sleep 0.4; picture shortcuts-program
    check "a program is kept by its name" "$(jq -r '.own[0].command' $saved)" "mgem launch mgem-control"
    super p; sleep 1.5
    check "and started" "$(windows)" mgem-control,mgem-shortcuts
    super q
    at 150 459; sleep 0.8
    check "one can be removed" "$(jq -c .own $saved) $(bound own)" "[] " ;;
letters)
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ workspace = 3 }))' > /dev/null
    kitty --title One > /dev/null 2>&1 & sleep 1.2
    kitty --title Two > /dev/null 2>&1 & sleep 1.2
    at_left() { hyprctl -j clients | jq -r 'min_by(.at[0]).title'; }
    active() { hyprctl -j activewindow | jq -r .title; }
    wide() { hyprctl -j activewindow | jq '.size[0]'; }
    left=$(at_left); right=$([ "$left" = One ] && echo Two || echo One)
    # From the edge Hyprland goes round to the other side.
    hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'title:^$right\$' }))" > /dev/null; sleep 0.3
    super h; check "H goes to the window on the left" "$(active)" "$left"
    super l; check "L to the one on the right" "$(active)" "$right"
    before=$(wide); type -M logo -M ctrl -k h -m ctrl -m logo; sleep 0.5
    check "with Ctrl it changes the size" "$([ "$(wide)" != "$before" ] && echo yes)" yes
    type -M logo -M shift -k h -m shift -m logo; sleep 0.5
    check "with Shift the window moves" "$(at_left)" "$right"
    super right; check "the arrows do what they did" "$(active)" "$left" ;;
several)
    open
    choose "file window"; at 336 501; super p; sleep 0.5
    check "a shortcut gets a second key" "$(bound files) $(jq -c .keys.files $saved)" '64 F,64 P ["SUPER + F","SUPER + P"]'
    picture shortcuts-several
    super p; sleep 1
    check "which works" "$(windows)" mgem-files,mgem-shortcuts
    super q; point $((x + 250)) $((y + 14)); click
    # The key that was added is marked; Left marks the first one.
    choose "file window"; type -k Left -k Delete; sleep 0.8
    check "the marked key is deleted" "$(bound files) $(jq -c .keys.files $saved)" '64 P ["SUPER + P"]'
    super f; sleep 1
    check "and does nothing any more" "$(windows)" mgem-shortcuts
    at 205 501; sleep 0.8
    check "the last one too" "$(bound files)$(jq -c .keys.files $saved)" '[]' ;;
login)
    echo '{ "keys": { "files": ["SUPER + P", "SUPER + Y"], "control": [] } }' > $saved; sleep 1
    # What a new login does: Hyprland reads the file made for it, and the shell is started.
    hyprctl reload > /dev/null; sleep 0.5; mgem-reload > /tmp/reload.log 2>&1; check "the shell starts again" "$?" 0; sleep 1
    check "after a new start the keys are still those" "$(bound files) $(bound control)" "64 P,64 Y "
    super f; super c; sleep 1
    check "the deleted ones do nothing" "$(windows)" ""
    super y; sleep 1.5
    check "and the added one works" "$(windows)" mgem-files ;;
older)
    echo '{ "keys": { "focus_left": "SUPER + F9", "focus_up": "", "focus_down_too": "" } }' > $saved; sleep 1
    check "a changed key leaves the letter" "$(bound focus_left)" "64 F9,64 H"
    check "and an emptied one the other" "$(bound focus_up) $(bound focus_down)" "64 K 64 down"
    # The file for Hyprland as it was made before there were lists, which is read until the shell has made another.
    cat > ~/.local/state/mgem/hyprland-keys.lua <<'LUA'
return { keys = { focus_left = "SUPER + F9", focus_left_too = "SUPER + H", focus_up = "SUPER + up", focus_up_too = "SUPER + up",
    focus_down = "", focus_down_too = "" }, own = {} }
LUA
    hyprctl reload > /dev/null; sleep 0.8
    check "the older file for Hyprland keeps both keys" "$(bound focus_left)" "64 F9,64 H"
    check "none twice and none that was taken away" "$(bound focus_up)/$(bound focus_down)" "64 up/"
    check "and what it says nothing of is usual" "$(bound focus_right)" "64 L,64 right"
    open; choose "usual keys for all"; main; sleep 0.8
    check "all get their usual keys again" "$(jq -c .keys $saved) $(bound focus_up)" '{} 64 K,64 up' ;;
dark)
    settings=~/.config/mgem/settings.json
    mode() { jq .dark "$settings"; }
    hold_down() { type -M logo -P d -s 1500 -p d -m logo; sleep 0.8; }
    check "Super+D is bound" "$(bound dark)" "64 D"
    super d; check "it makes the mode dark" "$(mode)" true
    super d; check "and light again" "$(mode)" false
    hold_down; check "held down it turns over once" "$(mode)" true
    point 140 14; click; sleep 0.4; picture shortcuts-dark-menu; type -k Escape
    super c; sleep 1.5; super d
    check "it turns over beside an open Control Panel" "$(windows) $(mode)" "mgem-control false"
    picture shortcuts-dark-panel
    type -k Escape; type -k Escape; sleep 0.8
    check "whose Cancel leaves that" "$(windows) $(mode)" " false"
    echo '{ "own": [{ "keys": "SUPER + D", "command": "touch /tmp/mine" }] }' > $saved; sleep 1
    super d; check "a Super+D of one's own stays that" "$(ls /tmp/mine) $(mode) $(bound dark)" "/tmp/mine false " ;;
files)
    check "both lists of the usual keys are the same" "$(hyprctl eval "
        local usual, made = dofile('/usr/share/mgem/hypr/keys.lua').usual, dofile('$HOME/.local/state/mgem/hyprland-keys.lua').lists
        for name, keys in pairs(usual) do if table.concat(made[name], ',') ~= table.concat(keys, ',') then error(name) end end
        for name in pairs(made) do if not usual[name] then error(name) end end")" ok
    echo '{ "keys": { "files": "super+p", "control": 5 } }' > $saved; sleep 1
    check "a file changed by hand is followed" "$(bound files) $(bound control)" "64 P 64 C"
    point 88 14; click; sleep 0.5; picture shortcuts-menu; type -k Escape
    echo '{ "keys": { "files": "SUPER + P", "lock": "SUPER + nonsense" } }' > $saved; sleep 1
    check "a key that is unknown leaves the others" "$(bound lock) $(bound leave)" " 65 E"
    echo '{ "keys": ' > $saved; sleep 1
    check "a file with a mistake changes nothing" "$(bound files)" "64 P"
    open; choose "file window"; at 205 501; sleep 0.6; picture shortcuts-broken
    check "and is not written over" "$(cat $saved)" '{ "keys": '
    type -M ctrl w -m ctrl; sleep 0.5
    echo '{}' > $saved
    echo 'hl.bind("SUPER + J", hl.dsp.exec_cmd("true"), { description = "Mine" })' >> ~/.config/mgem/hyprland.lua; hyprctl reload > /dev/null; sleep 0.8
    open; choose "mine"; picture shortcuts-mine
    choose "file window"; main; super j; picture shortcuts-stays
    check "a key of one's own config is not given away" "$(bound files)" "64 F" ;;
tap)
    tap_command
    taps "a tap of Super counts" 1 hold_super 60
    taps "one of 300 ms too" 1 hold_super 300
    holder=Super_R; taps "and one of the right Super" 1 hold_super 60; holder=Super_L
    twice() { hold_super 60; hold_super 60; }
    taps "two taps count twice" 2 twice
    taps "Super held for long does not" 0 hold_super 900
    taps "nor with a key that nothing has" 0 hold_super 100 -k j
    taps "nor with one that is a shortcut" 0 hold_super 100 -k p
    check "which does its own" "$(cat /tmp/other)" other
    taps "nor when that key is let go last" 0 \
        wtype -s 200 -P Super_L -M logo -s 40 -P p -s 40 -m logo -p Super_L -s 40 -p p -s 200
    taps "nor when it is one that nothing has" 0 \
        wtype -s 200 -P Super_L -M logo -s 40 -P j -s 40 -m logo -p Super_L -s 40 -p j -s 200
    taps "nor with a key that was down before" 0 \
        wtype -s 200 -P j -s 40 -P Super_L -M logo -s 40 -p j -s 40 -m logo -p Super_L -s 200
    taps "nor with Shift" 0 hold_super 100 -P Shift_L -M shift -s 20 -m shift -p Shift_L
    taps "nor with Shift let go last" 0 \
        wtype -s 200 -P Super_L -M logo -s 40 -P Shift_L -M shift -s 40 -m logo -p Super_L -s 40 \
        -m shift -p Shift_L -s 200
    taps "nor with Ctrl held before" 0 \
        wtype -s 200 -P Control_L -M ctrl -s 40 -P Super_L -M logo -s 40 -m logo -p Super_L -s 40 \
        -m ctrl -p Control_L -s 200
    taps "nor with Tab" 0 hold_super 100 -k Tab
    taps "nor with a key of another keyboard" 0 beside wtype -s 300 -k j
    taps "nor with Super of another keyboard" 0 beside wtype -s 300 -P Super_L -M logo -s 300 -m logo -p Super_L
    point 700 600
    taps "nor with a click" 0 beside clicks left
    taps "nor with one of the middle button" 0 beside clicks middle
    taps "nor with the wheel" 0 beside on_mouse hold wheel 6
    taps "nor with two fingers on a touchpad" 0 beside on_mouse hold fingers 6
    dragged() { on_mouse hold 100 0 & other=$!; sleep 0.3; hold_super 100; }
    taps "nor while a button is held that was pressed before" 0 dragged
    pulled() { hold_super 300 & other=$!; sleep 0.3; on_mouse hold 60 0; }
    taps "nor when the button is let go last" 0 pulled
    moved() { on_mouse wlrctl pointer move 5 5; }
    taps "but a mouse that only moves is no matter" 1 beside moved
    taps "and after all that a tap counts" 1 hold_super 60
    # Not a command, but something that Hyprland does by itself.
    echo '{ "keys": { "mode": ["SUPER"] } }' > $saved; sleep 1.2
    before="$(mgem mode)"; hold_super 60; sleep 0.4
    check "a tap can change the mode" "$before,$(mgem mode)" "desktop,strip" ;;
tapped)
    launcher() { hyprctl -j layers | grep -c '"namespace": "mgem-launcher"'; }
    check "from the start a tap does nothing" "$(hold_super 60; sleep 0.6; launcher)" 0
    echo '{ "keys": { "launch": ["SUPER + Space", "SUPER"] } }' > $saved; sleep 1.2
    hold_super 60; sleep 0.6; picture shortcuts-tapped
    check "a tap opens the launcher" "$(launcher)" 1
    hold_super 60; sleep 0.6
    check "and another one closes it" "$(launcher)" 0
    super space
    check "its usual key works too" "$(launcher)" 1
    hold_super 60; sleep 0.6
    check "and a tap closes it then" "$(launcher)" 0
    hold_super 60; sleep 0.6; type "termi"; sleep 0.3; hold_super 60; sleep 0.6
    check "also when something was typed" "$(launcher)" 0
    # A program that has all keys for as long as its window has the keyboard, as a virtual machine does.
    cat > /tmp/taking.py <<'PY'
import gi
gi.require_version("Gtk", "4.0")
from gi.repository import Gdk, Gtk
def start(app):
    window = Gtk.ApplicationWindow(application=app, title="taking")
    keys = Gtk.EventControllerKey()
    keys.connect("key-pressed", lambda _, key, *rest: print("down", Gdk.keyval_name(key), file=heard, flush=True))
    keys.connect("key-released", lambda _, key, *rest: print("up", Gdk.keyval_name(key), file=heard, flush=True))
    window.add_controller(keys)
    window.connect("map", lambda _: window.get_surface().inhibit_system_shortcuts(None))
    window.present()
heard = open("/tmp/heard", "w")
app = Gtk.Application()
app.connect("activate", start)
app.run()
PY
    tap_command
    python3 -I /tmp/taking.py > /tmp/taking.log 2>&1 & taking=$!; sleep 2.5
    check "the program has the keyboard" "$(hyprctl -j activewindow | jq -r .title)" taking
    taps "in a program that takes all keys a tap does nothing" 0 hold_super 60
    check "and goes to that" "$(paste -sd, /tmp/heard)" "down Super_L,up Super_L"
    kill $taking; sleep 0.8
    taps "after it a tap counts again" 1 hold_super 60
    held_over() { hold_super 300 & other=$!; sleep 0.3; hyprctl reload > /dev/null; }
    taps "one during which Hyprland reads its files is none" 0 held_over
    sleep 1; taps "but the next is" 1 hold_super 60
    hyprctl eval "hl.exec_cmd('mgem-lock')" > /dev/null; sleep 3
    check "the screen is locked" "$(hyprctl -j locked | jq .locked)" true
    taps "a tap does nothing there" 0 hold_super 60 ;;
recorded)
    open
    choose "by its name"; at 336 501; hold_super 60; sleep 0.8; picture shortcuts-tap
    check "a tap of Super is recorded as one more key" "$(jq -c .keys.launch $saved)" '["SUPER + Space","SUPER"]'
    check "and bound, for both sides" "$(bound launch)" "64 Space,64 Super_L,64 Super_R"
    choose "file window"; main; hold_super 900; sleep 0.3; picture shortcuts-tap-long
    check "Super held for long is not taken" "$(bound files)" "64 F"
    # J goes up while Super is down, which is no tap yet.
    wtype -s 200 -P j -s 60 -P Super_L -M logo -s 60 -p j -s 60 -k p -m logo -p Super_L -s 200; sleep 0.6
    check "a key pressed after that with Super is" "$(bound files)" "64 P"
    main; hold_super 60; sleep 0.4; picture shortcuts-tap-taken
    check "a tap is not taken from another unasked" "$(bound files)" "64 P"
    main; sleep 0.8
    check "but may be" "$(bound files) $(jq -c .keys.launch $saved)" '64 Super_L,64 Super_R null'
    choose "add a shortcut"; type -M ctrl f -m ctrl; type "a command" -k Return -k Return; sleep 0.4
    type 'echo tap >> /tmp/taps' -k Return; sleep 0.4; hold_super 60; sleep 0.4; main; sleep 0.8
    check "a command of one's own gets it too" "$(jq -c '[.own[].keys, .keys.files]' $saved)" '[["SUPER"],[]]'
    taps "and is run by it" 1 hold_super 60
    choose "echo tap"; at 544 459; hold_super 60; sleep 0.4; picture shortcuts-tap-again
    check "while keys are recorded the old one does nothing" "$(wc -l < /tmp/taps)" 1
    type -M ctrl w -m ctrl; sleep 0.5; echo '{}' > $saved
    echo 'hl.bind("SUPER + Super_L", hl.dsp.exec_cmd("true"), { release = true, description = "Mine" })' \
        >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 0.8
    open; choose "file window"; main; hold_super 60; sleep 0.4; picture shortcuts-tap-stays
    check "one of one's own config is not given away" "$(bound files)" "64 F" ;;
pages)
    # The keyboard of "type" has Page Down and Page Up only when it is told of them, also to be sent on.
    keys() { wtype -s 300 -p Next -p Prior "$@" -s 400; sleep 0.4; }
    check "both have their keys from the start" "$(bound page_down) $(bound page_up)" "64 V 65 V"
    echo '{ "own": [{ "keys": ["SUPER + V"], "command": "true" }] }' > $saved; sleep 1.2
    check "a key that one has given to a command stays with it" "$(bound page_down)|$(bound page_up)" "|65 V"
    echo '{}' > $saved; sleep 1.2
    open; choose "file window"; main; super v; picture shortcuts-pages
    check "while a key is recorded, Super+V is taken as the new one" "$(bound files)" "64 F"
    main; sleep 0.8
    check "and is given away when that is said" "$(bound files)|$(bound page_down)" "64 V|"
    type -M ctrl w -m ctrl; sleep 0.5
    echo '{ "own": [{ "keys": ["SUPER"], "command": "echo tap >> /tmp/taps" }] }' > $saved; sleep 1.2
    rm -f /tmp/taps
    # A program that says which keys it got, with the modifiers that it held to be down.
    cat > /tmp/heard.py <<'PY'
import gi
gi.require_version("Gdk", "4.0")
gi.require_version("Gtk", "4.0")
from gi.repository import Gdk, Gtk
heard = open("/tmp/heard", "a")
def say(way, key, state):
    print(way, Gdk.keyval_name(key), int(state & 0xff), file=heard, flush=True)
def start(app):
    window = Gtk.ApplicationWindow(application=app, title="heard")
    keys = Gtk.EventControllerKey()
    keys.connect("key-pressed", lambda _, key, code, state: say("down", key, state))
    keys.connect("key-released", lambda _, key, code, state: say("up", key, state))
    window.add_controller(keys)
    window.present()
app = Gtk.Application()
app.connect("activate", start)
app.run()
PY
    python3 -I /tmp/heard.py > /tmp/heard.log 2>&1 & program=$!; sleep 2.5
    heard() { paste -sd, /tmp/heard; : > /tmp/heard; }
    : > /tmp/heard
    keys -P Super_L -M logo -s 100 -k v -s 100 -m logo -p Super_L
    check "a program gets Page Down, without Super" "$(heard)" "down Super_L 0,down Page_Down 0,up Page_Down 0,up Super_L 0"
    keys -P Super_L -M logo -P Shift_L -M shift -s 100 -k v -s 100 -m shift -p Shift_L -m logo -p Super_L
    check "and Page Up, without Super and Shift" "$(grep Page /tmp/heard | paste -sd,)" \
        "down Page_Up 0,up Page_Up 0"
    : > /tmp/heard
    keys -P Super_L -M logo -s 100 -P v -s 1500 -p v -s 100 -m logo -p Super_L
    check "a key that is held goes on" "$([ "$(grep -c "down Page_Down" /tmp/heard)" -gt 5 ] && echo yes)" yes
    : > /tmp/heard; sleep 1
    check "and ends when it is let go" "$(heard)" ""
    check "letting go of Super after them is no tap of it" "$(cat /tmp/taps 2> /dev/null | wc -l)" 0
    hold_super 60; sleep 0.4
    check "which one tap alone is" "$(cat /tmp/taps 2> /dev/null | wc -l)" 1
    kill $program; sleep 0.8
    : > /tmp/tty
    kitty sh -c 'stty raw -echo; exec cat >> /tmp/tty' > /dev/null 2>&1 & terminal=$!; sleep 2.5
    keys -M logo -k v -m logo; keys -M logo -M shift -k v -m shift -m logo
    check "a terminal gets them too" "$(cat -v /tmp/tty)" "^[[6~^[[5~"
    kill $terminal; sleep 0.8
    mgem-shortcuts > /tmp/shortcuts.log 2>&1 & sleep 3
    seen() { read -r x y < <(hyprctl -j activewindow | jq -r '.at | join(" ")'); grim -g "$x,$((y + 95)) 500x180" -t ppm - | sha256sum; }
    keys -k Next; paged=$(seen); keys -k Prior; keys -M logo -k v -m logo
    check "and so does a window of MGEM's" "$(seen)" "$paged" ;;
esac
touch /tmp/shortcuts.log
check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/shortcuts.log | grep -vE 'locale|textinput')" ""
exit "$failed"
