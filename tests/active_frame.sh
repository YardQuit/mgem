#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that MGEM's own windows look active for as long as Hyprland calls them so, as the frames
# of mgem-frame do on other programs:
#   active_frame.sh menu     while a menu, the launcher or the desktop has the keyboard
#   active_frame.sh prompt   while the password prompt has it
#   active_frame.sh same     windows with one title, in one program and in two
#   active_frame.sh gone     when the active window closes, or is hidden and comes back
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
hyprctl dismissnotify > /dev/null

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
act() { hyprctl eval "$1" > /dev/null; }
focus() { act "hl.dispatch(hl.dsp.focus({ window = 'address:$1' }))"; }
put() { act "hl.dispatch(hl.dsp.window.move({ x = $2, y = $3, window = 'address:$1' }))"; }
address() { hyprctl -j clients | jq -r --arg class "$1" '.[] | select(.class == $class) | .address'; }
active() { hyprctl -j activewindow | jq -r '.address // empty'; }
# Prints the windows with the lines of the active one in their title, which other programs have above their window.
striped() {
    grim /tmp/active.png
    hyprctl -j clients | python3 -c '
import json, sys, gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf
picture = GdkPixbuf.Pixbuf.new_from_file("/tmp/active.png")
data, row, size = picture.get_pixels(), picture.get_rowstride(), picture.get_n_channels()
light = lambda x, y: sum(data[y * row + x * size:][:3])
found = []
for window in json.load(sys.stdin):
    x, y = window["at"]
    line = y + 8 if window["class"].startswith("mgem-") else y - 21
    if abs(light(x + 40, line) - light(x + 40, line + 2)) > 150:
        found.append(window["address"])
print(*found)'
}
# Checks that this window, and no other, looks active and is so for Hyprland.
only() { check "$1" "$(striped) $(active)" "$2 $2"; }

# Opens a program with two windows of one title. "second vanish" hides the second, "second appear" shows it.
pair() {
    cat > /tmp/pair.qml <<'QML'
//@ pragma AppId mgem-demo
import Quickshell
import Quickshell.Io
import Mgem.Settings
import Mgem.Toolkit
ShellRoot {
    Settings {}
    FrameWindow { title: "Same"; implicitWidth: 300; implicitHeight: 200 }
    FrameWindow { id: second; title: "Same"; implicitWidth: 300; implicitHeight: 200 }
    IpcHandler {
        target: "second"
        function appear(): void { second.visible = true; }
        function vanish(): void { second.visible = false; }
    }
}
QML
    QML_IMPORT_PATH=/usr/share/mgem/qml quickshell --path /tmp/pair.qml >> /tmp/pair.log 2>&1 &
    sleep 2.5
}
second() { quickshell ipc --path /tmp/pair.qml call second "$1" > /dev/null; }
# The windows of these programs, beside each other and clear of the menus.
spread() {
    mapfile -t windows < <(address mgem-demo)
    local places=("940 60" "940 440" "370 480" "40 480") n
    for n in "${!windows[@]}"; do put "${windows[$n]}" ${places[$n]}; done
    sleep 0.5
}

terminal() {
    kitty --title terminal -o confirm_os_window_close=0 -o remember_window_size=no \
        -o initial_window_width=300 -o initial_window_height=200 sleep 100 2> /dev/null &
    sleep 1.5
}

menu() {
    mgem-files > /dev/null 2>&1 & sleep 2.5
    terminal
    local name window
    put "$(address mgem-files)" 380 60; put "$(address kitty)" 940 480
    for name in mgem-files kitty; do
        window="$(address "$name")"
        focus "$window"; sleep 0.5
        only "$name: it looks active" "$window"
        point 30 14; click; sleep 0.4
        only "$name: also while a menu is open" "$window"
        type -k Escape; sleep 0.3
        only "$name: and when it was closed" "$window"
        mgem launch; sleep 0.6
        only "$name: under the launcher" "$window"
        type -k Escape; sleep 0.3
        point 100 690; click; sleep 0.3
        only "$name: after a click on the desktop" "$window"
    done
}

prompt() {
    pair; terminal; spread
    local window
    put "$(address kitty)" 370 480
    . /mgem/tests/made_up_system.sh
    told registered > /dev/null
    # MGEM keeps the prompt out of pictures, with all that is under its layer, and this looks at a picture.
    act "hl.layer_rule({ name = 'password-unseen', match = { namespace = '^mgem-password$' }, no_screen_share = false })"
    for window in "${windows[1]}" "$(address kitty)"; do
        focus "$window"; sleep 0.5
        echo "Set the clock" > "$state/ask"; sleep 1.2
        check "the prompt is there" "$(hyprctl -j layers | grep -c '"namespace": "mgem-password"')" 1
        only "the window looks active under it" "$window"
        type -k Escape; sleep 0.6
        only "and after it" "$window"
    done
}

same() {
    pair; pair; spread
    local n pause
    for n in 0 1 2 3; do
        focus "${windows[$n]}"; sleep 0.4
        point 30 14; click; sleep 0.3
        only "window $((n + 1)) of four alike keeps the look in a menu" "${windows[$n]}"
        type -k Escape
    done
    # Shorter and longer than a window waits before it takes the active one for itself.
    for pause in 0 0.02 0.09 0.12; do
        for n in 0 1 0 2 1 3 2 0 3 1; do focus "${windows[$n]}"; sleep "$pause"; done
        sleep 0.25
        only "changes $pause seconds apart leave one" "${windows[1]}"
        point 30 14; click; sleep 0.3
        only "also in a menu" "${windows[1]}"
        type -k Escape
    done
    # All of them before any window hears of the first.
    act "for _, n in ipairs({ '${windows[0]}', '${windows[1]}', '${windows[0]}', '${windows[2]}', '${windows[0]}' }) do
        hl.dispatch(hl.dsp.focus({ window = 'address:' .. n })) end"
    sleep 0.3
    only "so do changes at once" "${windows[0]}"
}

gone() {
    pair; spread
    local first="${windows[0]}" back other
    focus "$first"; sleep 0.3; focus "${windows[1]}"; sleep 0.3
    second vanish; sleep 0.5
    only "the other window takes over from one that is hidden" "$first"
    second appear; sleep 1
    spread
    back="$(address mgem-demo | grep -v "$first")"
    only "it comes back as the active one" "$back"
    point 30 14; click; sleep 0.4
    only "and keeps the look in a menu" "$back"
    second vanish; sleep 0.5
    # Hyprland then has no active window until one is chosen.
    only "when it goes under a menu none has the look" ""
    type -k Escape; sleep 0.3; focus "$first"; sleep 0.5
    only "until the other one is chosen" "$first"
    terminal
    other="$(address kitty)"
    put "$other" 370 480; sleep 0.3
    only "a window of another program takes it over" "$other"
    act "hl.dispatch(hl.dsp.window.close())"; sleep 0.6
    only "and gives it back when it closes" "$first"
}

case "${1:-}" in
    menu | prompt | same | gone) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
[ ! -e /tmp/pair.log ] || check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/pair.log | grep -v locale)" ""
[ "$failed" = 0 ] || cp /tmp/active.png "/mgem/.project/tools/check/tmp-active-$1.png"
exit "$failed"
