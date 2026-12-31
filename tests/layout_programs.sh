#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that a layout of Strip starts its programs, each in its own place, in a real MGEM session with made-up
# programs. Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session". The parts:
#   layout_programs.sh order     the slowest is the first place, the quickest the last; the first gets the keyboard
#   layout_programs.sh free      a place without a program is for the next window that the person opens
#   layout_programs.sh full      with windows there nothing starts, small ones do not count
#   layout_programs.sh late      a program that never opens a window or fails, and one that comes too late
#   layout_programs.sh first     a splash screen, a login, a second window
#   layout_programs.sh single    one that runs already opens the window, and the same program in two places
#   layout_programs.sh away      the person goes to another workspace, opens a window there and comes back
#   layout_programs.sh twice     the layout is used twice, a window is closed, the person arranges the windows
#   layout_programs.sh missing   one that is not installed, and a wrapped one
#   layout_programs.sh locked    the screen is locked while they start
#   layout_programs.sh window    a program is given to a place in the window by keys, moves with it and goes
#   layout_programs.sh menu      the View menu on an empty workspace, and "Save this layout..." with programs
#   layout_programs.sh reload    the configuration is read again while they start
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
export XDG_CURRENT_DESKTOP=MGEM:Hyprland LC_ALL=C.UTF-8
settings=~/.config/mgem/settings.json
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.3}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.3}"; }
go() { act "focus({ workspace = $1 })"; }

# A program with this id, whose steps are as made_up_program.py takes them.
program() { # id, steps
    local id=$1 step line="/mgem/tests/made_up_program.py"
    shift
    if [ "$1" = --single ]; then line+=" --single"; shift; fi
    line+=" $id"
    for step; do line+=" \"$step\""; done
    mkdir -p ~/.local/share/applications
    printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=The $id" "Exec=${wrap:-}python3 $line" \
        > ~/.local/share/applications/"$id".desktop
}
# Saves the layout "Work" of three places, with these programs, and goes to workspace 2.
layout() {
    echo '{"stripLayouts": [{"name": "Work", "widths": [40, 25, 35], "programs": ["'"$1"'", "'"$2"'", "'"$3"'"]},
        {"name": "Plain", "widths": [50, 50]}]}' > "$settings"
    sleep 1.5
    go 2
}
# Opens a window as the person does.
own() { hyprctl eval "hl.exec_cmd('python3 /mgem/tests/made_up_program.py ${2:-own} \"window $1\"')" > /dev/null; }
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
await() { # title
    for _ in $(seq 80); do
        hyprctl -j clients | jq -e --arg title "$1" 'any(.[]; .title == $title and .mapped)' > /dev/null && break
        sleep 0.1
    done
    sleep "${2:-0.7}"
}
# The windows of a workspace from left to right, each with its width.
row() {
    hyprctl -j clients | jq -r --arg name "$1" '[.[] | select(.workspace.name == $name and (.floating | not))]
        | sort_by(.at) | map("\(.title) \(.size[0])") | join(", ")'
}
small() { hyprctl -j clients | jq -r '[.[] | select(.floating) | "\(.title) on \(.workspace.name)"] | sort | join(", ")'; }
used() { hyprctl -j activewindow | jq -r '.title // ""'; }
place() { hyprctl -j activeworkspace | jq -r .name; }
# Makes the time to wait for programs run out.
expire() {
    sed -i 's/\["till"\] = [0-9]*/["till"] = 1/g' "$XDG_RUNTIME_DIR/mgem-places.lua"
    hyprctl reload config-only > /dev/null; sleep 0.8
}
picture() { grim "/mgem/.project/tools/check/tmp-layout-programs-$1.png"; }

order() {
    program slow "wait 2.5" "window Slow"
    program middle "wait 1.2" "window Middle"
    program quick "window Quick"
    layout slow middle quick
    check "it is said that it was done" "$(mgem layout Work; echo $?)" 0
    check "the workspace is in Strip" "$(mgem mode), $(mgem layout)" "strip, Work"
    await Quick; check "the quickest fills the screen" "$(row 2)" "Quick 1258"
    await Middle; check "the next stands before it" "$(row 2)" "Middle 517, Quick 729"
    check "and has the keyboard" "$(used)" Middle
    await Slow; check "the slowest is first" "$(row 2)" "Slow 496, Middle 306, Quick 432"
    check "the first place has the keyboard" "$(used)" Slow
    picture order
    expire
    check "after the time nothing is kept" "$(grep -c layout "$XDG_RUNTIME_DIR/mgem-places.lua")" 0
}

free() {
    program quick "window Quick"
    program slow "wait 2" "window Slow"
    layout slow "" quick
    mgem layout Work
    await Quick
    own Mine; await Mine
    check "one that the person opens gets the free place" "$(row 2)" "Mine 517, Quick 729"
    check "and the keyboard" "$(used)" Mine
    await Slow
    check "the slow one has its own" "$(row 2)" "Slow 496, Mine 306, Quick 432"
    check "but not the keyboard" "$(used)" Mine
    own More; await More
    check "a fourth is one more" "$(hyprctl -j clients | jq '[.[] | select(.workspace.name == "2")] | length')" 4
}

full() {
    program quick "window Quick"
    layout quick "" ""; mgem mode grid
    own Mine; await Mine
    mgem layout Work 2> /tmp/said; sleep 1
    check "with a window in a grid nothing starts" "$(titles), $(cat /tmp/said)" "Mine, mgem: Layouts are for a workspace in Strip."
    mgem mode strip; sleep 0.5
    mgem layout Work; sleep 1
    check "nor in Strip" "$(titles), $(mgem layout)" "Mine, Work"
    act "window.close()"; go 3
    hyprctl eval "hl.exec_cmd('python3 /mgem/tests/made_up_program.py own \"dialog Small\"')" > /dev/null; await Small
    mgem layout Plain 2> /tmp/said
    check "a layout without programs is for Strip" "$(cat /tmp/said)" "mgem: Layouts are for a workspace in Strip."
    mgem layout Work; await Quick
    check "a small window does not count" "$(row 3), $(small)" "Quick 1258, Small on 3"
}

late() {
    program never "wait 60"
    program fails "fail"
    program tardy "wait 8" "window Tardy"
    layout never fails tardy
    mgem layout Work
    own Mine; await Mine
    check "no place is free while they are waited for" "$(grep -c "mgem-spot" <(hyprctl -j clients))" 0
    expire
    own Other; await Other
    await Tardy
    check "after the time no window is caught" "$(row 2 | tr -d '0-9 ')" "Mine,Other,Tardy"
    check "and it opens where the person is, with the keyboard" "$(used)" Tardy
    # One place has its window here.
    go 3
    program quick "window Quick"
    layout never "" quick; go 3
    mgem layout Work; await Quick
    own Next; await Next
    act "window.close({ window = 'title:^Next$' })"
    expire
    own Third; await Third
    check "a place that never had a program is still free then" "$(row 3)" "Third 517, Quick 729"
    own Last; await Last
    check "that of the program is let go" "$(row 3)" "Third 306, Last 496, Quick 432"
}

first() {
    program splash "dialog Splash" "wait 1.5" "window Real" "close Splash"
    program login "window Login" "wait 2" "window Inside" "close Login"
    program two "wait 0.3" "window One" "window Two"
    layout splash login two
    mgem layout Work
    await Splash 0.2
    check "a splash screen takes no place" "$(small)" "Splash on 2"
    go 3
    await Inside 1
    check "each program has its place, a second window comes last" "$(row 2 | sed 's/ [0-9][0-9]*//g')" "Real, Inside, One, Two"
    check "the widths are those of the places" "$(row 2 | grep -o '[0-9]*' | head -3 | paste -sd' ')" "496 306 432"
    check "nothing came here" "$(row 3)" ""
}

single() {
    program one --single "wait 0.4" "window Shared"
    program quick "window Quick"
    layout one quick one
    go 4; mgem mode strip
    hyprctl eval "hl.exec_cmd('python3 /mgem/tests/made_up_program.py --single one \"window Before\"')" > /dev/null; await Before
    go 2
    # The process from before takes its own steps again, as its first start said.
    mgem layout Work; sleep 3
    check "the old process fills both places" "$(row 2 | sed 's/ [0-9][0-9]*//g')" "Before, Quick, Before"
    check "its first window stays" "$(row 4)" "Before 1258"
    check "with the widths of the layout" "$(row 2 | grep -o '[0-9]*' | paste -sd' ')" "496 306 432"
}

away() {
    program slow "wait 3" "window Slow"
    program middle "wait 2" "window Middle"
    program quick "window Quick"
    layout slow middle quick
    mgem layout Work; await Quick 0.2
    go 3
    own Mine; await Mine
    await Slow
    check "they come where they belong" "$(row 2)" "Slow 496, Middle 306, Quick 432"
    check "the person stays" "$(place) $(used)" "3 Mine"
    go 2
    check "the first place has the keyboard then" "$(used)" Slow
}

twice() {
    program slow "wait 1.5" "window Slow"
    program quick "wait 0.8" "window Quick"
    layout slow "" quick
    mgem layout Work; mgem layout Work
    await Slow; sleep 0.5
    check "used twice it starts once" "$(titles)" "Quick Slow"
    act "window.close({ window = 'title:Slow' })" 0.8
    check "one that is closed leaves the rest" "$(row 2)" "Quick 1258"
    own Mine; await Mine
    check "the next window has the free place" "$(row 2 | sed 's/ [0-9][0-9]*//g')" "Mine, Quick"
    act "focus({ window = 'title:^Quick$' })"; lua 'mgem.move("left")' 0.6; lua 'mgem.move("left")' 0.8
    check "an order made by hand stays" "$(row 2)" "Quick 770, Mine 476"
    own More; await More
    check "and one more opens beside the one in use" "$(row 2 | sed 's/ [0-9][0-9]*//g')" "Quick, More, Mine"
    act "window.close({ window = 'title:More' })"
    act "window.close({ window = 'title:Quick' })"; act "window.close({ window = 'title:Mine' })" 0.8
    mgem layout Work; await Slow
    check "on an empty workspace it starts them again" "$(titles)" "Quick Slow"
}

missing() {
    program quick "window Quick"
    wrap="env -i HOME=$HOME XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR WAYLAND_DISPLAY=$WAYLAND_DISPLAY PATH=/usr/bin " \
        program bare "wait 1" "window Bare"
    wrap="bwrap --dev-bind / / --unshare-pid " program boxed "wait 1.5" "window Boxed"
    layout gone bare boxed
    mgem layout Work; await Boxed
    check "one without its environment is known by its class, one in a sandbox by its key" "$(row 2)" "Bare 517, Boxed 729"
    sleep 2.2
    check "one notice says what is not there" "$(jq -c '[.notices[] | [.title, .text]]' ~/.local/state/mgem/notices.json)" \
        '[["Layouts","gone is not installed, so its place stays free."]]'
    own Mine; await Mine
    check "the place is free" "$(row 2)" "Mine 496, Bare 306, Boxed 432"
}

locked() {
    program slow "wait 2" "window Slow"
    program quick "wait 1" "window Quick"
    layout slow "" quick
    mgem layout Work
    mgem-lock wait; sleep 4
    check "they open behind the lock" "$(row 2)" "Slow 665, Quick 581"
    type "open sesame" -k Return; sleep 2
    check "the first place has the keyboard after it" "$(hyprctl -j locked | jq .locked) $(used)" "false Slow"
}

reload() {
    program slow "wait 2.5" "window Slow"
    program quick "window Quick"
    layout slow quick ""
    mgem layout Work; await Quick 0.2
    hyprctl reload config-only > /dev/null
    await Slow
    check "the places outlast it" "$(row 2)" "Slow 770, Quick 476"
    check "and the keyboard goes to the first" "$(used)" Slow
}

saved() { jq -c '.stripLayouts[0] | [.widths, .programs]' "$settings"; }

window() {
    program apple "window Apple"
    program banana "window Banana"
    layout "" "" gone
    mgem-layout > /tmp/layout.log 2>&1 &
    for _ in $(seq 60); do
        read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-layout" and .title == "Layouts") | .at | join(" ")')
        [ -n "${x:-}" ] && break
        sleep 0.1
    done
    sleep 1.5; picture window
    # From the list past the four buttons and "Rename..." to the borders, and on to the windows.
    type -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab
    type -k Right -k Return; sleep 0.8; type "bana"; picture choice; type -k Return; sleep 0.8
    check "by keys the second place gets a program" "$(saved)" '[[40,25,35],["","banana","gone"]]'
    type -k Left -k Return; sleep 0.8; type "the app" -k Return; sleep 0.8
    check "and the first" "$(saved)" '[[40,25,35],["apple","banana","gone"]]'
    picture window-programs
    type -k Tab -k Tab -k space; sleep 0.8
    check "a place moves with its program" "$(saved)" '[[25,40,35],["banana","apple","gone"]]'
    # Both arrows can be used in the middle.
    type -M shift -k Tab -k Tab -k Tab -m shift; type -k Right -k Return; sleep 0.8; type -k Return; sleep 0.8
    check "\"No program\" takes one away" "$(saved)" '[[25,40,35],["banana","apple",""]]'
    act "focus({ window = 'class:mgem-layout' })"
    mgem layout Work; await Apple
    check "with this window alone there the programs start" "$(row 2 | sed 's/ [0-9][0-9]*//g')" "Banana, Apple, Layouts"
}

menu() {
    program apple "window Apple"
    program banana "wait 0.5" "window Banana"
    layout apple "" banana; go 3
    point 140 14; click; type -k l -k Return; sleep 0.4; picture menu
    type -k w -k Return; await Banana
    check "the menu starts them where Strip was not chosen" "$(mgem mode), $(row 3)" "strip, Apple 665, Banana 581"
    point 140 14; click; type -k l -k Return; sleep 0.3; type -k s -k Return; sleep 1.2; picture save
    type -M ctrl a -m ctrl; type Mine; type -k Tab -k Tab -k space; sleep 1.5; picture saved
    check "a layout can be saved with the programs of the windows" \
        "$(jq -c '.stripLayouts[] | select(.name == "Mine")' "$settings")" '{"name":"Mine","widths":[53,47],"programs":["apple","banana"]}'
}

case "${1:-}" in
    order | free | full | late | first | single | away | twice | missing | locked | window | menu | reload) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
