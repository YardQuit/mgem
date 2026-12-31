#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session the windows that the person floats in a strip or a grid. Runs inside a session on a
# screen of 1280 x 720 at scale 1, started by "dev session", which gives it "type". The parts do not depend on each
# other and can run in sessions side by side:
#   floating.sh strip     floating and going back in a strip, with the widths and a layout
#   floating.sh grid      the same in a grid
#   floating.sh kept      a change of mode, a reload, other workspaces, full size, another screen
#   floating.sh stacks    a stack that floats
#   floating.sh frames    what the frame has, of other programs and of MGEM's own
#   floating.sh dialogs   that dialogs stay in front, and are not laid out
#   floating.sh keys      the key, one's own use of it, and the View menu
#   floating.sh always    a program that floats in every mode, by a line in one's own hyprland.lua
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
state="${XDG_STATE_HOME:-$HOME/.local/state}/mgem"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.5}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.4}"; }
open() { for title in "$@"; do act "exec_cmd('kitty --title $title')" 0.9; done; }
to() { act "focus({ window = 'title:^$1\$' })" 0.2; }
look() { echo "$1" > ~/.config/mgem/settings.json; sleep 1.3; }
super() { type -M logo -k "$1" -m logo; sleep 0.4; }
used() { hyprctl -j activewindow | jq -r .title; }
# Prints a value of the window with this title or class.
of() { hyprctl -j clients | jq -c --arg name "$1" "[.[] | select(.title == \$name or .class == \$name)][0] | $2"; }
place() { of "$1" '.at + .size | map(tostring) | join(" ")' | tr -d '"'; }
# Prints the windows of a workspace that are laid out, by their places, then those that float.
row() {
    hyprctl -j clients | jq -r --arg name "$1" '[.[] | select(.workspace.name == $name)] | sort_by(.at)
        | [map(select(.floating | not)), map(select(.floating))] | map(map(.title) | join(" ")) | join(" | ")'
}
widths() { hyprctl -j clients | jq -r --arg name "$1" '[.[] | select(.workspace.name == $name and (.floating | not))]
    | sort_by(.at) | map(.size[0] | tostring) | join(" ")'; }

strip() {
    look '{"stripWindows": 3}'
    act 'focus({ workspace = 2 })'
    open a b c d
    to b; super g
    check "a window floats, and the others close up" "$(row 2), $(widths 2)" "a c d | b, 411 412 411"
    check "it is in use" "$(used)" b
    super g
    check "it goes back between its neighbours" "$(row 2), $(widths 2)" "a b c d | , 411 412 411 411"
    check "and is still in use" "$(used)" b
    to a; super g; super g
    check "so does the first" "$(row 2)" "a b c d | "
    to d; super g; super g
    check "and the last" "$(row 2)" "a b c d | "
    to b; super g; to a; act 'window.close()'; to b; super g
    check "with the one on its left gone, it stands before that on its right" "$(row 2)" "b c d | "
    to c; super g; to b; act 'window.close()'; to d; act 'window.close()'; to c; super g
    check "with both gone, it is laid out all the same" "$(row 2)" "c | "
    open e; to c; super g
    act 'window.resize({ x = 500, y = 300 })'; act 'window.move({ x = 300, y = 200 })'
    super g; super g
    check "it floats where it did the last time" "$(place c)" "300 200 500 300"
    point 700 300; open under
    check "one that opens below it, with the pointer there, is in use" "$(used)" under
    act 'window.close()'; to c

    look '{"stripLayouts": [{"name": "Code", "widths": [60, 40]}], "stripUses": [{"name": "2", "layout": "Code"}]}'
    super g; to e; open f
    check "a layout holds for those that are laid out" "$(row 2), $(widths 2)" "c e f | , 750 496 750"
    to e; super g
    check "when one floats, the next takes its place" "$(row 2), $(widths 2)" "c f | e, 750 496"
    super w
    check "Super+W leaves the one that floats" "$(row 2), $(widths 2)" "c f | e, 750 496"
    super g
    check "and back it has the width of its place" "$(row 2), $(widths 2)" "c e f | , 750 496 750"
}

grid() {
    act 'focus({ workspace = 3 })'
    # One on the left with the full height, and two on the right.
    open a; act 'layout("preselect r")'; open b; act 'layout("preselect d")'; open c
    before="$(place a), $(place b), $(place c)"
    to c; super g
    check "the others close up" "$(row 3), $(place b)" "a b | c, 646 67 623 642"
    super g
    check "it goes back below its neighbour" "$(place a), $(place b), $(place c)" "$before"
    to b; super g; super g
    check "and above it" "$(place a), $(place b), $(place c)" "$before"
    to a; super g
    check "one that stood beside two" "$(row 3)" "b c | a"
    super g
    check "comes to the left of one of them" "$(hyprctl -j clients | jq -c 'map({ (.title): .at }) | add
        | [.a[0] < .b[0] and .a[1] == .b[1], .a[0] < .c[0] and .a[1] == .c[1]] | sort')" "[false,true]"
    to c; act 'window.close()'; to a; act 'window.close()'
    super g; super g
    check "the only one fills the screen again" "$(place b)" "11 67 1258 642"
}

kept() {
    act 'focus({ workspace = 2 })'
    open a b c; to b; super g
    act 'window.resize({ x = 500, y = 300 })'; act 'window.move({ x = 300, y = 200 })'
    at="$(place b)"
    mgem mode grid; sleep 0.6
    check "a grid leaves it floating in its place" "$(row 2 | grep -o '|.*'), $(place b)" "| b, $at"
    mgem mode desktop; sleep 0.6
    check "so does a desktop" "$(place b)" "$at"
    super g; sleep 0.3
    check "where the key does nothing" "$(place b), $(of b .floating)" "$at, true"
    mgem mode strip; sleep 0.6
    check "and it floats again in a strip" "$(row 2 | grep -o '|.*'), $(place b)" "| b, $at"
    hyprctl reload > /dev/null; sleep 1.2
    check "Hyprland reading its settings again changes nothing" "$(row 2 | grep -o '|.*'), $(place b)" "| b, $at"
    mgem reload; sleep 4
    check "nor does MGEM starting again" "$(row 2 | grep -o '|.*'), $(place b)" "| b, $at"
    act 'window.move({ workspace = 3 })'
    check "it floats on another workspace" "$(row 3), $(place b)" " | b, $at"
    act 'window.move({ workspace = 1 })'; act 'window.move({ workspace = 2 })'
    check "and by way of a desktop" "$(row 2 | grep -o '|.*'), $(place b)" "| b, $at"
    act 'window.fullscreen({ mode = "maximized" })' 0.8
    check "its full box fills the room" "$(of b .fullscreen)" 1
    act 'window.fullscreen({ mode = "maximized" })' 0.8
    check "and puts it back" "$(of b '[.fullscreen, .floating]'), $(place b)" "[0,true], $at"
    act 'window.fullscreen({ mode = "maximized" })' 0.8
    super g; super g
    check "laid out from full size, it still knows its place" "$(place b)" "$at"
    hyprctl output create headless SECOND > /dev/null; sleep 1
    lua "hl.monitor({ output = 'SECOND', mode = '1920x1080@60', position = '1280x0', scale = 1 })" 1
    act 'focus({ monitor = "SECOND" })'; lua 'mgem.set("strip")'
    to b; act "window.move({ workspace = 4, window = 'title:^b\$' })"
    check "it floats on another screen" "$(of b '[.monitor, .workspace.id, .floating, .at[0] >= 1280]')" "[1,4,true,true]"
    hyprctl output remove SECOND > /dev/null; sleep 1.2
    check "and is on the first when that one goes" "$(of b '[.floating, .at[0] < 1200, .at[1] > 30]')" "[true,true,true]"
}

stacks() {
    act 'focus({ workspace = 2 })'
    open a b c; to b; type -M logo -M alt -k Right -m alt -m logo; sleep 0.4
    super g
    check "a stack floats as one" "$(row 2)" "a | c b"
    check "in one place" "$(place b)" "$(place c)"
    open d
    check "a new window comes to it and floats too" "$(row 2 | grep -o '^[^|]*'), $(of d '.grouped | length')" "a , 3"
    mgem mode grid; sleep 0.6
    check "all of it goes on floating in another mode" "$(hyprctl -j clients | jq -c 'map(select(.floating).title) | sort')" '["b","c","d"]'
    mgem mode desktop; sleep 0.6; mgem mode strip; sleep 0.6
    check "and by way of a desktop" "$(hyprctl -j clients | jq -c 'map(select(.floating).title) | sort')" '["b","c","d"]'
    type -M logo -M alt -k Down -m alt -m logo; sleep 0.5
    check "one that leaves it floats by itself" "$(of d '[.floating, .grouped]')" "[true,[]]"
    to b; super g
    check "the rest is laid out as one" "$(row 2 | grep -o '|.*'), $(of b .floating) $(of c .floating), $(place b)" "| d, false false, $(place c)"
    super s
    check "taken apart, both are laid out" "$(hyprctl -j clients | jq -c 'map(select(.floating).title)')" '["d"]'
    # On a desktop one that floats everywhere can come to one that does not.
    mgem mode desktop; sleep 0.6
    lua "for i, t in ipairs({ 'b', 'd' }) do hl.dispatch(hl.dsp.window.move({ x = i * 400 - 300, y = 200, window = 'title:^' .. t .. '\$' })) end"
    act "window.move({ x = 100, y = 600, window = 'title:^a\$' })"; act "window.move({ x = 100, y = 650, window = 'title:^c\$' })"
    to d; type -M logo -M alt -k Left -m alt -m logo; sleep 0.4
    check "it stands in the stack" "$(of d '.grouped | length')" 2
    mgem mode strip; sleep 0.6
    check "and is laid out with it" "$(of d .floating) $(of b .floating)" "false false"
}

# Prints which parts of a frame are seen around the contents of a window, which has its title outside or, with
# "inside", drawn by itself.
frame() {
    local x y width height
    read -r x y width height < <(place "$1")
    [ "${2:-}" = inside ] || { y=$((y - 28)); height=$((height + 45)); }
    grim -g "$x,$y ${width}x$height" -t ppm - | python3 -c '
import sys
data = sys.stdin.buffer.read()
width, height = map(int, data.split(maxsplit=3)[1:3])
points = data[-width * height * 3:]
def ink(x, y): return sum(points[(y * width + x) * 3:][:3]) < 150
def drawn(left, top, right, bottom): return len({ink(x, y) for y in range(top, bottom) for x in range(left, right)}) > 1
parts = []
if any(all(ink(x, y) for x in range(20, width - 20)) for y in (27, 28)): parts.append("title")
# Without a box the pattern of the title is there, and leaves no room beside a mark.
if drawn(8, 8, 19, 20) and not drawn(22, 8, 27, 20): parts.append("close")
if drawn(width - 19, 8, width - 8, 20) and not drawn(width - 27, 8, width - 22, 20): parts.append("full")
if drawn(width - 12, height - 12, width - 4, height - 4): parts.append("sizer")
print(*parts or ["nothing"])'
}

frames() {
    act 'focus({ workspace = 2 })'
    act "exec_cmd('mgem-files')" 2; act "exec_cmd('mgem-network')" 2; open a
    for mode in strip grid; do
        mgem mode "$mode"; sleep 0.6
        for name in a mgem-files mgem-network; do
            # What is under a window can be taken for a part of it.
            inside=$([ "$name" = a ] || echo inside) all="title close full sizer"
            [ "$name" != mgem-network ] || all="title close sizer"
            act "focus({ window = '$([ "$name" = a ] && echo "title:^a\$" || echo "class:$name")' })"; super g; sleep 0.4
            check "$name floats with the frame of a desktop, $mode" "$(frame "$name" "$inside")" "$all"
            mgem titles; sleep 1.2
            check "also where the others have no title bars" "$(frame "$name" "$inside")" "$all"
            check "with the line of any window" "$(hyprctl getprop "address:$(of "$name" .address | tr -d '"')" border_size | grep -o '[0-9]*' | tail -1)" \
                "$([ "$name" = a ] && echo 1 || echo 0)"
            super g; sleep 0.4
            check "and has none when it is laid out" "$(of "$name" .floating), $([ "$name" = a ] || frame "$name" inside | grep -o title)" "false, "
            mgem titles; sleep 1.2
        done
    done
    read -r x y width height < <(place a)
    to a; super g; read -r x y width height < <(place a)
    drag $((x + 200)) $((y - 14)) $((x + 260)) $((y + 26))
    # The hand has gone a few pixels before it counts as dragging.
    near() { [ $(($1 - $2)) -ge -6 ] && [ $(($1 - $2)) -le 6 ] && echo near; }
    read -r left top wide high < <(place a)
    check "it is moved by its title" "$(near "$left" $((x + 60))) $(near "$top" $((y + 40))) $wide $high" "near near $width $height"
    drag $((left + wide - 6)) $((top + high + 8)) $((left + wide - 56)) $((top + high - 22))
    read -r x y width height < <(place a)
    check "and sized by its sizer" "$x $y $(near "$width" $((wide - 50))) $(near "$height" $((high - 30)))" "$left $top near near"
    act "focus({ window = 'class:mgem-files' })"; super g; super s; sleep 0.6
    check "a stack of MGEM's own has the title from the plugin" "$(frame mgem-files)" "title close full sizer"
}

dialogs() {
    act 'focus({ workspace = 3 })'
    open a
    cat > /tmp/ask.py <<'PY'
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk
ask = Gtk.Window(title="ask", resizable=False)
ask.set_size_request(300, 200)
ask.show_all()
Gtk.main()
PY
    act "exec_cmd('python3 /tmp/ask.py')" 1.5
    check "a dialog floats" "$(row 3)" "a | ask"
    super g
    check "the key does nothing to it" "$(row 3), $(of ask '.tags | map(select(startswith("mgem-floated"))) | length')" "a | ask, 0"
    to a; super g
    front() { hyprctl repl 'local names = {} for _, one in ipairs(hl.get_workspace_windows("3")) do names[#names + 1] = one.title end return names[#names]'; }
    check "one that is floated does not cover it" "$(front)" ask
    act "window.pin({ window = 'title:^a\$' })"; to a; super g
    check "a pinned window stays as it is" "$(of a '[.floating, .pinned]')" "[true,true]"
}

always() {
    echo 'mgem.always_float("org.example.Calc")' >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 1
    calc() { act "exec_cmd('kitty --class $1 --title $2 -o remember_window_size=no -o initial_window_width=400 -o initial_window_height=300')" 0.9; }
    middle() { of "$1" '[(.at[0] * 2 + .size[0] - 1280 | fabs) < 3, (.at[1] * 2 + .size[1] - 748 | fabs) < 3]'; }
    act 'focus({ workspace = 2 })'; open a
    calc org.example.Calc b; calc orgXexample.Calc c
    check "it floats in a strip, and one of another class does not" "$(row 2)" "a c | b"
    check "in the middle under the menu bar" "$(middle b)" "[true,true]"
    at="$(place b)"
    to a; lua 'mgem.stacks.toggle()'; calc org.example.Calc d
    check "another one stays out of the stack in use" "$(of d '[.floating, .grouped]')" "[true,[]]"
    act 'window.close()'; to a; lua 'mgem.stacks.toggle()'
    mgem mode grid; sleep 0.6
    check "it floats on in a grid" "$(row 2 | grep -o '|.*'), $(place b)" "| b, $at"
    mgem mode desktop; sleep 0.6; mgem mode strip; sleep 0.6
    check "and by way of a desktop" "$(row 2), $(place b)" "a c | b, $at"
    to b; super n
    check "it can be hidden" "$(row 2)" "a c | "
    type -M logo -M shift -k n -m shift -m logo; sleep 0.6
    check "and comes back where it was" "$(row 2), $(place b)" "a c | b, $at"
    to b; act 'window.fullscreen({ mode = "fullscreen" })' 0.8
    check "it fills the screen" "$(place b)" "0 0 1280 720"
    act 'window.fullscreen({ mode = "fullscreen" })' 0.8
    check "and no longer" "$(row 2), $(place b)" "a c | b, $at"
    act 'window.move({ workspace = 3 })'
    check "it floats on another workspace" "$(row 3), $(place b)" " | b, $at"
    super g
    check "Super+G lays it out" "$(row 3)" "b | "
    mgem mode strip; sleep 0.6
    check "and so it stays" "$(row 3)" "b | "
    super g
    check "until the key floats it again" "$(row 3)" " | b"
}

keys() {
    bound() { hyprctl -j binds | jq -r --arg name "mgem: $1" '.[] | select(.description == $name) | "\(.modmask) \(.key)"'; }
    check "Super+G is the usual key" "$(bound float)" "64 G"
    act 'focus({ workspace = 2 })'; open a b
    # The menu that hangs from View, and the ninth of its lines that can be chosen.
    point 130 13; click; sleep 0.4
    point 200 249; click; sleep 0.6
    check "the View menu floats the window" "$(row 2), $(used)" "a | b, b"
    point 130 13; click; sleep 0.4; grim "/mgem/.project/tools/check/tmp-floating-menu.png" 2> /dev/null
    point 200 249; click; sleep 0.6
    check "and lays it out again" "$(row 2), $(used)" "a b | , b"
    type x; sleep 0.3
    check "the window has the keyboard" "$(hyprctl -j activewindow | jq -r .title)" b
    echo '{ "own": [{ "keys": "SUPER + G", "command": "touch /tmp/mine" }] }' > ~/.config/mgem/shortcuts.json; sleep 1.5
    check "a command of one's own keeps the key" "$(bound own), $(bound float)" "64 G, "
    super g; sleep 0.4
    check "and it alone is done" "$(ls /tmp/mine), $(row 2)" "/tmp/mine, a b | "
}

case "${1:-}" in
    strip | grid | kept | stacks | frames | dialogs | keys | always) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
