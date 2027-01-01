#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks layouts of Strip with windows above each other in a real MGEM session. Runs inside a session on a screen of
# 1280 x 720 at scale 1, started by "dev session", which gives it "point", "click", "drag" and "type". The parts do not
# depend on each other and can run in sessions side by side:
#   strip_splits.sh open       a new window opens below the one in use while its place has room
#   strip_splits.sh use        a layout with splits for windows that are open, by command, and one without for them
#   strip_splits.sh hand       heights and rows made by hand, and Super+W
#   strip_splits.sh full       a window fills the screen and comes back to its row
#   strip_splits.sh float      it floats and comes back
#   strip_splits.sh hide       it is hidden and comes back
#   strip_splits.sh stack      a stack is one window of a place, and is taken apart
#   strip_splits.sh leave      a window leaves a stack to each side, also in a layout without splits
#   strip_splits.sh stay       a stack in a row that stays for the next window
#   strip_splits.sh mode       another mode and back, a reload and a new start of mgem-shell
#   strip_splits.sh closing    a window closes, and one goes to another workspace
#   strip_splits.sh plain      without a layout with splits nothing is put above another
#   strip_splits.sh screens    a second screen, which exists only in memory, and a turned one
#   strip_splits.sh programs   the programs of a layout with splits start in their places
#   strip_splits.sh save       what is on the screen as a new layout, with its heights and programs
#   strip_splits.sh window     the window: a split, a height, a program below, joined again
#   strip_splits.sh older      with a mgem-frame that can only set widths, until the next login
#   strip_splits.sh refused    what mgem-frame is asked for that does not fit
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
export XDG_CURRENT_DESKTOP=MGEM:Hyprland LC_ALL=C.UTF-8
settings=~/.config/mgem/settings.json
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.5}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.5}"; }
super() { type -M logo "${@:2}" -k "$1" -m logo; sleep 0.8; }
# Waits for each window, which takes the focus when it comes.
open() {
    local title
    for title in "$@"; do
        act "exec_cmd('kitty --title $title')" 0
        for _ in $(seq 100); do
            hyprctl -j activewindow | jq -e --arg title "$title" '.title == $title' > /dev/null && break
            sleep 0.1
        done
        sleep 0.4
    done
}
to() { act "focus({ window = 'title:^$1\$' })" 0.3; }
look() { echo "$1" > "$settings"; sleep 1.3; }
saved() { jq -c "$1" "$settings"; }
layouts='"stripLayouts": [{"name": "Split", "widths": [40, 60], "below": [[], [{"height": 40}]]},
    {"name": "Four", "widths": [50, 50], "below": [[{"height": 30}], [{"height": 50}]]},
    {"name": "Flat", "widths": [30, 30, 40]}]'
# Uses a layout on workspace 2, with other settings in front of it.
begin() {
    look "{${2:-}$layouts, \"stripUses\": [${1:+{\"name\": \"2\", \"layout\": \"$1\"\}}]}"
    act 'focus({ workspace = 2 })'
}
# Prints how the windows of a workspace stand: the places from left to right, each with its width in percent, and those
# above each other with a slash between them and their heights in percent.
stand() {
    hyprctl -j clients | jq -r --arg name "$1" '[.[] | select(.workspace.name == $name and (.floating | not)
        and (.grouped == [] or .visible))] | group_by(.at[0]) | map(sort_by(.at[1])
        | (if length > 1 then .[1].at[1] - .[0].at[1] - .[0].size[1] else 0 end) as $between
        | (map(.size[1] + $between) | add) as $all
        | "\((.[0].size[0] + 14) / 12.72 | round): " + (length as $rows | map(.title
            + (if $rows > 1 then " \((.size[1] + $between) * 100 / $all | round)" else "" end)) | join(" / ")))
        | join(", ")'
}
# Prints how many windows are in the stack of one, or 0 for one that is in none.
stacked() { hyprctl -j clients | jq --arg title "$1" '.[] | select(.title == $title) | .grouped | length'; }
shell() { mgem reload > /dev/null 2>&1; sleep "${1:-3}"; }

open_part() {
    begin Split
    open a
    check "one window fills the screen" "$(stand 2)" "100: a"
    open b
    check "the second goes to the next place" "$(stand 2)" "40: a, 60: b"
    open c
    check "the third below the one in use" "$(stand 2)" "40: a, 60: b 60 / c 40"
    open d
    check "with no room left it goes beside" "$(stand 2 | cut -d, -f1-2)" "40: a, 60: b 60 / c 40"
    open e
    check "and begins the places again" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d, 60: e"
    open f
    check "with their rows" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d, 60: e 60 / f 40"
    act 'focus({ workspace = 3 })'
    lua 'mgem.set("strip", "3")'
    open g h
    check "a workspace without a layout has none above each other" "$(stand 3)" "50: g, 50: h"
}

use() {
    begin
    open a b c d
    check "without a layout all stand side by side" "$(stand 2)" "50: a, 50: b, 50: c, 50: d"
    mgem layout Four; sleep 1.2
    check "the open windows fill the places from the top" "$(stand 2)" "50: a 70 / b 30, 50: c 50 / d 50"
    mgem layout Split; sleep 1.2
    check "another one" "$(stand 2 | tr -d ' 0-9:')" "a,b/c,d"
    mgem layout Flat; sleep 1.2
    check "one without splits has them side by side" "$(stand 2)" "30: a, 30: b, 40: c, 30: d"
    mgem layout Four; sleep 1.2
    mgem layout --none; sleep 1.2
    check "and none too" "$(stand 2)" "50: a, 50: b, 50: c, 50: d"
}

hand() {
    begin Split
    open a b c
    to b
    act 'window.resize({ x = 0, y = -60, relative = true })'
    check "a height is changed by hand" "$(stand 2 | grep -c 'b 60')" 0
    changed=$(stand 2)
    hyprctl reload config-only > /dev/null; sleep 1
    check "it holds when the settings are read again" "$(stand 2)" "$changed"
    check "and leaves the layout alone" "$(saved '.stripLayouts[0].below')" '[[],[{"height":40}]]'
    super w
    check "Super+W gives the heights again" "$(stand 2)" "40: a, 60: b 60 / c 40"
    to a
    act 'window.move({ direction = "right" })'
    check "a third one is put into a place by hand" "$(stand 2 | tr -d ' 0-9:' | tr -cd ', /' | wc -c)" 2
    open d
    check "and stays there when another opens" "$(stand 2 | grep -o '/' | wc -l)" 2
}

full() {
    begin Split
    open a b c d
    for title in b c; do
        to "$title"
        act 'window.fullscreen({ mode = "fullscreen" })' 0.8
        act 'window.fullscreen({ mode = "fullscreen" })' 1
        check "$title comes back to its row from the whole screen" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    done
    super z; super z
    check "also by the key" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    act 'window.fullscreen({ mode = "maximized" })' 0.8
    act 'window.fullscreen({ mode = "maximized" })' 1
    check "and from the room of the strip" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    to b
    act 'window.fullscreen({ mode = "fullscreen" })' 0.8
    to c
    to b
    act 'window.fullscreen({ mode = "fullscreen" })' 0.8
    check "also when another had the keyboard meanwhile" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    to b
    act 'window.fullscreen({ mode = "fullscreen" })' 0.8
    open e
    act 'window.close()' 0.8
    hyprctl -j clients | jq -e 'any(.[]; .fullscreen > 0)' > /dev/null && {
        to b; act 'window.fullscreen({ mode = "fullscreen" })' 0.8; }
    check "and when one opens and closes" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
}

float() {
    begin Split
    open a b c d
    for title in b c a; do
        to "$title"
        lua 'mgem.float()' 0.8
        check "$title floats" "$(stand 2 | grep -c "$title")" 0
        lua 'mgem.float()' 1
        check "$title comes back to its row and place" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    done
    to b; lua 'mgem.float()' 0.8
    to c; lua 'mgem.float()' 0.8
    to b; lua 'mgem.float()' 0.8
    to c; lua 'mgem.float()' 1
    check "two that were above each other too" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    to b; lua 'mgem.float()' 0.8
    to c; open e
    check "a new one takes the row of one that floats" "$(stand 2)" "40: a, 60: c 60 / e 40, 40: d"
    to b; lua 'mgem.float()' 1
    check "which comes back beside them" "$(stand 2)" "40: a, 60: c 60 / e 40, 40: b, 60: d"
}

hide() {
    begin Split
    open a b c d
    for title in c b; do
        to "$title"
        lua 'mgem.hiding.hide()' 0.8
        check "$title is hidden" "$(stand 2 | grep -c "$title")" 0
        lua "mgem.hiding.bring_back(hl.get_window('title:^$title\$'))" 1
        check "$title comes back to its row" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    done
}

stack() {
    begin Split
    open a b c d
    to d
    lua 'mgem.stacks.move("left")' 1
    check "a stack has the row of its window" "$(stand 2 | tr -d ' 0-9:')" "a,d/c"
    check "and its height" "$(stand 2)" "40: a, 60: d 60 / c 40"
    lua 'mgem.stacks.toggle()' 1
    check "taken apart the first one stays in the row" "$(stand 2 | grep -oE '60: b 60 / [cd] 40')" "60: b 60 / c 40"
    to d
    lua 'mgem.stacks.move("left")' 1
    check "two are a stack again" "$(stand 2 | grep -o , | wc -l)" 1
    lua 'mgem.stacks.move("right")' 1
    check "one that leaves by a key stays at the side that was chosen" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    # Into the stack, to its first place, and out of it.
    for _ in 1 2 3; do lua 'mgem.stacks.move("left")' 1; done
    check "and at the left, with the width there" "$(stand 2)" "40: a, 60: d, 40: b 60 / c 40"
    to b
    open e
    check "and nothing else moves when a window opens" "$(stand 2 | grep -o 'b 60 / c 40')" "b 60 / c 40"
}

leave() {
    begin Split
    open a b c d
    to d
    lua 'mgem.stacks.move("left")' 1
    lua 'mgem.stacks.move("down")' 1
    check "down out of a stack goes beside it where the place is full" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    lua 'mgem.stacks.move("left")' 1
    to c; act 'window.close()' 1
    to d
    lua 'mgem.stacks.move("down")' 1
    check "and below it where there is room" "$(stand 2)" "40: a, 60: b 60 / d 40"
    mgem layout Flat; sleep 1.2
    open e f
    before=$(stand 2)
    check "a layout without splits" "$before" "30: a, 30: b, 40: d, 30: e, 30: f"
    # In at the left, on to the first place, and out.
    to d
    for _ in 1 2 3; do lua 'mgem.stacks.move("left")' 1; done
    check "left out of a stack there takes the width of its new place" "$(stand 2)" \
        "30: a, 30: d, 40: b, 30: e, 30: f"
    to b
    lua 'mgem.stacks.move("left")' 1
    lua 'mgem.stacks.move("right")' 1
    check "so does right" "$(stand 2)" "30: a, 30: d, 40: b, 30: e, 30: f"
    to d
    lua 'mgem.stacks.move("right")' 1
    check "a stack that one joins from the left has the width of its new place" \
        "$(stand 2 | grep -oE '[0-9]+:' | paste -sd' ')" "30: 30: 40: 30:"
    lua 'mgem.stacks.move("left")' 1
    to b
    lua 'mgem.stacks.move("left")' 1
    # This one has never stood in the strip by itself.
    open g
    lua 'mgem.stacks.toggle()' 1
    check "and all of a stack that is taken apart" "$(stand 2 | grep -oE '[0-9]+:' | paste -sd' ')" \
        "30: 30: 40: 30: 30: 40:"
}

stay() {
    begin Split '"stacksStay": true, '
    open a b c d
    to b
    lua 'mgem.stacks.toggle()' 1
    act 'window.close()' 1
    check "the last of a stack in a row closes" "$(stand 2)" "40: a, 60: c, 40: d"
    open n
    check "the next window begins it again in its row" "$(stand 2), $(stacked n)" "40: a, 60: n 60 / c 40, 40: d, 1"
    act 'window.close()' 1
    act 'focus({ workspace = 3 })'; open u
    act "exec_cmd('kitty --title m', { workspace = '2 silent' })" 1.5
    check "one that opens unseen has the row at once" "$(stand 2), $(stacked m)" "40: a, 60: m 60 / c 40, 40: d, 0"
    act 'focus({ workspace = 2 })' 1
    check "and begins the stack there when one goes there" "$(stand 2), $(stacked m)" \
        "40: a, 60: m 60 / c 40, 40: d, 1"
}

mode() {
    begin Split
    open a b c d
    # Before any change of the mode, which writes down how they stand once more.
    to b; lua 'mgem.float()' 0.8
    hyprctl reload > /dev/null; sleep 1.5
    lua 'mgem.float()' 1
    check "the row of one that floated during a reload is known" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    lua 'mgem.set("grid", "2")' 1
    lua 'mgem.set("strip", "2")' 1
    check "a grid and back" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    lua 'mgem.set("desktop", "2")' 1
    lua 'mgem.set("strip", "2")' 1
    check "a desktop and back" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    hyprctl reload > /dev/null; sleep 1.5
    check "the configuration read again" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    shell
    check "and a new start of MGEM's programs" "$(stand 2)" "40: a, 60: b 60 / c 40, 40: d"
    # What it reads at a reload, in another form.
    for odd in 'sign = {}, columns = {}' 'columns = { { { address = "stack", within = {} } } }'; do
        echo "return { [\"2\"] = { $odd } }" > "$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/mgem-rows.lua"
        hyprctl reload > /dev/null; sleep 1.5
        check "a file with $odd stops nothing" \
            "$(hyprctl repl 'local fine, fault = pcall(mgem.follow); return tostring(fault)')" nil
    done
}

closing() {
    begin Split
    open a b c d
    to b; act 'window.close()' 1
    check "the next window does not take the row of one that closed" "$(stand 2)" "40: a, 60: c, 40: d"
    to c; open s
    to c; lua 'mgem.stacks.toggle()' 1
    # Into the stack of c, which is the first in it and closes.
    to d; lua 'mgem.stacks.move("left")' 1
    # In a grid, where it does not stand in that row.
    lua 'mgem.set("grid", "2")' 1
    act "window.close({ window = 'title:^c\$' })" 1
    lua 'mgem.set("strip", "2")' 1
    check "a stack keeps its row when its first window closes" "$(stand 2)" "40: a, 60: d 60 / s 40"
    act "window.close({ window = 'title:^s\$' })" 1
    to d
    open e
    open f
    check "a new one does" "$(stand 2)" "40: a, 60: d 60 / e 40, 40: f"
    to e
    act 'window.move({ workspace = 3, follow = false })' 0.8
    check "one goes to another workspace" "$(stand 2)" "40: a, 60: d, 40: f"
    to a; act 'window.close()' 1
    check "the places count from the left when the first goes" "$(stand 2 | tr -d ' /')" "40:d,60:f"
}

plain() {
    begin Flat
    open a b c
    check "a layout without splits is as before" "$(stand 2)" "30: a, 30: b, 40: c"
    to c
    act 'window.move({ direction = "left" })'
    check "one that is put above another by hand" "$(stand 2 | grep -o / | wc -l)" 1
    before=$(stand 2 | sed 's/[0-9]*//g')
    to a
    open d
    check "stays there when a window opens" "$(stand 2 | grep -o / | wc -l)" 1
    act 'window.close()' 0.8
    check "and closes" "$(stand 2 | sed 's/[0-9]*//g')" "$before"
}

screens() {
    begin Split
    open a b c
    hyprctl output create headless SECOND > /dev/null; sleep 1.5
    lua "hl.monitor({ output = 'SECOND', mode = '1080x1920@60', position = '2000x0', scale = '1' })" 1
    act "workspace.move({ workspace = 2, monitor = 'SECOND' })" 1
    check "on another screen, which is upright" "$(stand 2 | sed 's/^[0-9]*//; s/, [0-9]*:/,/')" ": a, b 60 / c 40"
    act "workspace.move({ workspace = 2, monitor = '$(hyprctl -j monitors | jq -r '.[0].name')' })" 1
    check "and back" "$(stand 2)" "40: a, 60: b 60 / c 40"
}

# A program that is known, which opens a window with the name of the program as its class and title.
made() {
    local name
    mkdir -p ~/.local/share/applications
    for name in "$@"; do
        printf '[Desktop Entry]\nType=Application\nName=%s\nExec=kitty --class %s --title %s\nStartupWMClass=%s\n' \
            "$name" "$name" "$name" "$name" > ~/.local/share/applications/"$name".desktop
    done
    sleep 1.5
}

programs() {
    made one two three
    look '{"stripLayouts": [{"name": "Work", "widths": [40, 60], "programs": ["one", "two"],
        "below": [[], [{"height": 40, "program": "three"}]]}]}'
    act 'focus({ workspace = 4 })'
    mgem layout Work; sleep 5
    check "each program is in its place and row" "$(stand 4)" "40: one, 60: two 60 / three 40"
    act 'focus({ workspace = 5 })'
    sed -i 's/^Exec=/Exec=sh -c "sleep 1.5; exec \\"\\$@\\"" x /' ~/.local/share/applications/two.desktop
    sleep 1.5
    mgem layout Work; sleep 6
    check "also when the upper one is late" "$(stand 5)" "40: one, 60: two 60 / three 40"
}

save() {
    made one two
    begin Split
    act "exec_cmd('kitty --class one --title a')" 1.5
    act "exec_cmd('kitty --class two --title b')" 1.5
    open c
    to b; act 'window.resize({ x = 0, y = -60, relative = true })'
    seen=$(stand 2)
    point 140 14; click; type -M shift -k l -m shift -k Return; sleep 0.3; type -k s -k Return; sleep 1.2
    grim /mgem/.project/tools/check/tmp-splits-save.png
    # The other answer takes the programs too.
    type -M ctrl a -m ctrl; type Mine; type -k Tab -k Tab -k Return; sleep 1.5
    layout=$(saved '.stripLayouts[-1]')
    check "the open windows are taken with their heights" "$(jq -r '.widths | join("/")' <<< "$layout")" "40/60"
    check "the height is as it stands" "$(jq -r '.below[1][0].height' <<< "$layout")" "$(sed 's/.* //' <<< "$seen")"
    check "with the programs that are known" "$(jq -c .programs <<< "$layout")" '["one","two"]'
}

# Takes the window of the layouts out of the strip, to a place and a size that it has elsewhere.
afloat() {
    lua "local window = hl.get_window('class:mgem-layout')
        hl.dispatch(hl.dsp.window.float({ action = 'enable', window = window }))
        hl.dispatch(hl.dsp.window.resize({ x = 896, y = 644, window = window }))
        hl.dispatch(hl.dsp.window.move({ x = 192, y = 56, window = window }))" 1
}

window() {
    begin Split
    open a b c
    mgem-layout >> /tmp/layout.log 2>&1 &
    sleep 2.5
    afloat
    grim /mgem/.project/tools/check/tmp-splits-window.png
    # From the list past the five buttons and the border between places to that between two above each other.
    type -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab
    type -k Up -k Up; type -M ctrl s -m ctrl; sleep 1
    check "the border between two above each other moves with the arrows" "$(saved '.stripLayouts[0].below')" \
        '[[],[{"height":42}]]'
    check "and the windows follow" "$(stand 2)" "40: a, 60: b 58 / c 42"
    type -k Tab -k Right -k Down; type -M ctrl e -m ctrl; sleep 0.3
    grim /mgem/.project/tools/check/tmp-splits-three.png
    check "a split is not saved at once" "$(saved '.stripLayouts[0].below')" '[[],[{"height":42}]]'
    type -M ctrl s -m ctrl; sleep 1
    check "saved it is there" "$(saved '.stripLayouts[0].below')" '[[],[{"height":21},{"height":21}]]'
    to c
    open d
    check "and a new window comes to it" "$(stand 2)" "40: a, 60: b 58 / c 21 / d 21"
    act "focus({ window = 'class:mgem-layout' })"
    type -M ctrl j -m ctrl; type -M ctrl j -m ctrl; type -M ctrl s -m ctrl; sleep 1
    check "joined twice it is one again" "$(saved '.stripLayouts[0].below')" '[]'
    check "and the windows stand side by side" "$(stand 2)" "40: a, 60: b, 40: c, 60: d"
}

# As with the mgem-frame before this one, which goes on until the next login: it has a function for the widths alone.
older() {
    echo 'dofile("/mgem/tests/older_frame.lua")' >> ~/.config/mgem/hyprland.lua
    begin Split
    hyprctl reload > /dev/null; sleep 1.5
    check "the function is not there" "$(hyprctl repl 'return tostring(hl.plugin.mgem_frame.arrange_strip)')" nil
    open a b c
    check "windows stand side by side with their widths" "$(stand 2)" "40: a, 60: b, 40: c"
    # The function goes only after the session has started here, and the next change of a mode writes it down.
    lua 'mgem.set("grid", "8")'
    check "the session says so" \
        "$(jq -c '[.widths, .rows]' "${XDG_STATE_HOME:-$HOME/.local/state}/mgem/modes.json")" "[true,false]"
    check "so does the command" "$(mgem layout Four 2>&1)" \
        "mgem: mgem-frame is still the old one until the next login, so no windows stand above each other."
    check "but not for a layout without splits" "$(mgem layout Flat 2>&1)" ""
    sleep 1
    check "whose windows get its widths" "$(stand 2)" "30: a, 30: b, 40: c"
    to b
    act 'window.fullscreen({ mode = "fullscreen" })' 0.8
    act 'window.fullscreen({ mode = "fullscreen" })' 1
    lua 'mgem.float()'; lua 'mgem.float()' 1
    check "the whole screen and floating are as they were" "$(stand 2)" "30: a, 30: b, 40: c"
    mgem layout Split > /dev/null 2>&1; sleep 1
    lua 'mgem.set("desktop", "8")'
    mgem-layout >> /tmp/layout.log 2>&1 &
    sleep 2.5
    afloat
    grim /mgem/.project/tools/check/tmp-splits-older.png
}

refused() {
    begin Split
    open a b c
    local a b c odd before
    read -r a b c < <(hyprctl -j clients | jq -r '[.[] | select(.workspace.name == "2")] | sort_by(.title)
        | map(.address) | join(" ")')
    before=$(stand 2)
    # Hyprland goes on with the windows as they were, whatever it is asked for.
    for odd in "" "1, 2, 3" "'x', {}, 'y'" "{}, '$b'" "{ 4, 5 }, '$b'" "{ {} }, '$b'" "{ { { '$b' } } }, '$b'" \
        "{ { { '$a' } }, { { '$b' }, { '$b' } }, { { '$c' } } }, '$b'" \
        "{ { { '$a' } }, { { '$b' }, { '0x1' } } }, '$b'" \
        "{ { { '$a' } }, { { '$b' }, { '$c' }, { '0x1' } } }, '$b'" \
        "{ { { '$a' } }, { { '$b' }, { '$c' } }, {} }, '$b'" \
        "{ { { '$a' } }, { { '$b', 0/0 }, { '$c' } } }, '$b'" \
        "{ { { '$a' } }, { { '$b', -1 }, { '$c' } } }, '$b'" \
        "{ { { '$a' } }, { { '$b', 1/0 }, { '$c' } } }, '$b'" \
        "{ { { '$a' } }, { { '$b', 'x' }, { '$c' } } }, '$b'" \
        "{ { width = 'wide', { '$a' } }, { { '$b' }, { '$c' } } }, '$b'" \
        "{ { width = -1, { '$a' } }, { { '$b' }, { '$c' } } }, '$b'" \
        "{ { { '$a' } }, { { '$b' }, { '$c' } } }, 42" \
        "{ { { '$a' } }, { { '$b' }, { '$c' } } }, '0x1'"; do
        hyprctl eval "hl.plugin.mgem_frame.arrange_strip($odd)" > /dev/null
        sleep 0.2
        [ "$(stand 2)" = "$before" ] || check "arrange_strip($odd) is passed over" "$(stand 2)" "$before"
    done
    check "what does not fit is passed over" "$(stand 2)" "$before"
    lua "answer = hl.plugin.mgem_frame.arrange_strip(
        { { width = 0.5, { '$c', 0.3 }, { '$a', 0.7 } }, { width = 0.5, { '$b' } } }, '$b')"
    check "what fits is done" "$(stand 2), $(hyprctl repl 'return tostring(answer)')" "50: c 30 / a 70, 50: b, true"
}

case "${1:-}" in
    open) open_part ;;
    use | hand | full | float | hide | stack | leave | stay | mode | closing | plain | screens | programs | save | \
        window | older | refused) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
touch /tmp/layout.log
check "mgem-layout has nothing to complain of" \
    "$(grep -E 'WARN|ERROR' /tmp/layout.log | grep -vE 'locale|textinput|portal|previously tracked')" ""
check "nor has Hyprland" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
