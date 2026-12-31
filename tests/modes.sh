#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the modes in a real MGEM session: how windows and dialogs follow, and what
# is remembered. Runs inside a session on a screen of 1280 x 720 at scale 1. The
# parts do not depend on each other and can run in sessions side by side:
#   modes.sh follow     windows and dialogs when the mode changes
#   modes.sh switch     workspaces, title bars and the command
#   modes.sh colours    the frames of the active window and the others
set -uo pipefail
[ -e /run/.containerenv ] || { echo "This runs only in a container." >&2; exit 2; }
failed=0
state="${XDG_STATE_HOME:-$HOME/.local/state}/mgem"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Prints a value of the window with a title that begins so.
of() { hyprctl -j clients | jq -c --arg title "$1" "[.[] | select(.title | startswith(\$title))][0] | $2"; }
run() { hyprctl eval "hl.exec_cmd([[$1]])" > /dev/null; sleep "${2:-1.5}"; }
go() { hyprctl dispatch "hl.dsp.focus({ workspace = $1 })" > /dev/null; sleep 0.3; }
mode() { mgem mode "$1"; sleep 0.5; }

follow() {
    run mgem-files
    work=$(mktemp -d)
    cat > "$work/dialog.py" <<'PY'
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gtk
main = Gtk.Window(title="Main")
main.set_default_size(500, 300)
main.show_all()
ask = Gtk.Dialog(title="Ask", transient_for=main)
ask.set_default_size(200, 100)
GLib.timeout_add(500, lambda: ask.show_all())
Gtk.main()
PY

    check "the first workspace is a desktop" "$(mgem mode)" desktop
    place="$(of Home/ '[.at, .size]')"
    check "a window has its own size" "$(of Home/ .size)" "[700,480]"
    run "python3 $work/dialog.py" 2
    check "and so has another program's" "$(of Main '[.floating, .size]')" "[true,[500,300]]"

    mode grid
    check "the mode is changed" "$(mgem mode)" grid
    check "the file says so" "$(jq -r '."1"' "$state/modes.json")" grid
    check "windows are laid out" "$(of Home/ .floating) $(of Main .floating)" "false false"
    check "a dialog still floats" "$(of Ask '[.floating, .size]')" "[true,[200,100]]"
    grim /tmp/grid.png

    hyprctl reload config-only > /dev/null; sleep 0.7
    check "a reload keeps the mode" "$(mgem mode) $(of Home/ .floating)" "grid false"

    mode desktop
    check "back in its old place" "$(of Home/ '[.at, .size]')" "$place"

    go 3
    run kitty
    check "a grid lays a new window out" "$(of /mgem .floating)" false
    mode strip
    check "a strip too" "$(of /mgem .floating)" false
    mode desktop
    check "a window without a place gets one" "$(of /mgem '[.floating, .size[0] < 900, .at[0] > 0]')" "[true,true,true]"
    rm -r "$work"
}

# Prints whether some of the screen has the colour, or none. It is drawn a shade or two beside what was asked.
seen() {
    grim -t ppm - | python3 -c '
import sys
picture, colour = sys.stdin.buffer.read(), bytes.fromhex(sys.argv[1])
points = picture[-1280 * 720 * 3:]
found = sum(all(abs(a - b) < 6 for a, b in zip(points[at:at + 3], colour)) for at in range(0, len(points), 3))
print("some" if found > 1000 else "none")' "$1"
}

colours() {
    mkdir -p ~/.config/mgem
    set_look() { echo "{ \"gridTitles\": false, $1 }" > ~/.config/mgem/settings.json; sleep 1.5; }
    set_look '"frameColour": "#d6336c"'
    go 3; run kitty; run kitty
    check "the active frame has its colour, the other is grey" "$(seen d6336c) $(seen 737373) $(seen 2f6bff)" "some some none"
    set_look '"frameColour": "#d6336c", "otherFrames": "#2f6bff"'
    check "the other gets one of its own" "$(seen d6336c) $(seen 737373) $(seen 2f6bff)" "some none some"
    place="$(hyprctl -j clients | jq -c '[.[] | [.address, .at, .size]] | sort')"
    before="$(grim - | md5sum)"
    hyprctl dispatch 'hl.dsp.window.cycle_next()' > /dev/null; sleep 0.7
    check "they change places with the focus" "$([ "$(grim - | md5sum)" != "$before" ] && seen 2f6bff)" some
    check "and nothing moves" "$(hyprctl -j clients | jq -c '[.[] | [.address, .at, .size]] | sort')" "$place"
    set_look '"frameColour": "#d6336c", "otherFrames": "none"'
    check "the other can have none" "$(seen d6336c) $(seen 737373) $(seen 2f6bff)" "some none none"
    check "which moves nothing either" "$(hyprctl -j clients | jq -c '[.[] | [.address, .at, .size]] | sort')" "$place"
    check "nothing is wrong in what Hyprland reads" "$(grep -c 'other_frames = "00000000"' "$state/hyprland-look.lua")" 1
}

switch() {
    run mgem-files
    place="$(of Home/ '[.at, .size]')"
    hyprctl eval 'hl.dispatch(hl.dsp.window.move({ workspace = 2, window = "class:mgem-files", follow = false }))' > /dev/null
    sleep 0.5
    check "a window moved to a strip is laid out" "$(of Home/ '[.workspace.id, .floating]')" "[2,false]"
    hyprctl eval 'hl.dispatch(hl.dsp.window.move({ workspace = 1, window = "class:mgem-files", follow = false }))' > /dev/null
    sleep 0.5
    check "and floats again on the desktop" "$(of Home/ '[.workspace.id, .floating, [.at, .size]]')" "[1,true,$place]"

    go 5
    check "the later workspaces are desktops" "$(mgem mode)" desktop
    check "a desktop keeps its title bars" "$(mgem titles 2>&1)" \
        "mgem: Windows on a desktop always have title bars."
    check "no such mode" "$(mgem mode tabs 2>&1)" 'mgem: There is no mode "tabs".'

    go 2
    mgem titles; sleep 1
    check "titles are switched for the strip" \
        "$(jq -c '[.stripTitles, .gridTitles]' ~/.config/mgem/settings.json)" "[false,null]"
    run kitty
    grim /tmp/clean.png
    border() { hyprctl getprop "class:^$1\$" border_size | grep -o '[0-9]*' | tail -1; }
    check "a clean window has the frame" "$(border kitty)" 3
    mgem titles; sleep 1
    check "with a title bar only a line" "$(border kitty)" 1

    # What the keys do. A key with Super cannot be pressed from here.
    act() { hyprctl eval "$1" > /dev/null; sleep 0.5; }
    go 3
    run kitty
    run "kitty --title Second"
    act 'mgem.next()'
    check "the mode after the grid is the desktop" "$(mgem mode)" desktop
    act 'mgem.next() mgem.next()'
    check "and two on, the grid" "$(mgem mode) $(of Second .floating)" "grid false"
    before="$(of Second '.at[0]')"
    if [ "$before" -lt 600 ]; then side=right; else side=left; fi
    act "hl.dispatch(hl.dsp.window.move({ direction = '$side', window = 'title:Second' }))"
    check "a window moves in the grid" "$(($(of Second '.at[0]') != before))" 1
    before="$(of Second '.size[0]')"
    act 'hl.dispatch(hl.dsp.window.resize({ x = 40, y = 0, relative = true }))'
    check "and the edge beside it too" "$(($(of Second '.size[0]') != before))" 1
}

case "${1:-}" in
    follow | switch | colours) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
