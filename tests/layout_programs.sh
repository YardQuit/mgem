#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that a layout of Strip starts its programs, each in its own place, in a real MGEM session with made-up
# programs. Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session". The parts:
#   layout_programs.sh order     the slowest is the first place, the quickest the last; who has the keyboard
#   layout_programs.sh wiped     one that writes over what it was started with is the slowest and the first place
#   layout_programs.sh popup     one from before that writes over its variables opens a small window meanwhile
#   layout_programs.sh marked    the mark of a program is there and other variables are not
#   layout_programs.sh free      a place without a program is for the next window that the person opens
#   layout_programs.sh full      with windows there nothing starts, small ones do not count
#   layout_programs.sh late      a program that never opens a window or fails, and one that comes too late
#   layout_programs.sh first     a splash screen, a login, a second window
#   layout_programs.sh single    one that runs already opens the window, and the same program in two places
#   layout_programs.sh away      the person goes to another workspace, opens a window there and comes back
#   layout_programs.sh apart     the person is on an empty workspace, and on one whose desktop was clicked
#   layout_programs.sh gone      a window is sent to another workspace, one is hidden, and one was before
#   layout_programs.sh box       a password box has the keyboard, and one of a program of the layout
#   layout_programs.sh whole     a window fills the screen
#   layout_programs.sh keyboard  the launcher has the keyboard, the desktop was clicked, it follows the pointer
#   layout_programs.sh other     another layout, and another mode, while the programs start
#   layout_programs.sh hand      the person starts the same program, and the file with the places is of another form
#   layout_programs.sh twice     the layout is used twice, a window is closed, the person arranges the windows
#   layout_programs.sh missing   one that is not installed, and a wrapped one
#   layout_programs.sh locked    the screen is locked while they start
#   layout_programs.sh window    a program is given to a place in the window by keys, moves with it and goes
#   layout_programs.sh menu      the View menu on an empty workspace, and "Save this layout..." with programs
#   layout_programs.sh stack     a stack is in use, here and on another workspace, and one of a single window
#   layout_programs.sh kept      the workspace remembers a stack
#   layout_programs.sh hidden    programs known by their class alone open more than one window
#   layout_programs.sh before    a process from before opens two windows for one start, and a dialog of its own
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
# Changes the settings as jq says.
change() { jq -c "$1" "$settings" > /tmp/new && cp /tmp/new "$settings"; sleep "${2:-1.5}"; }
# Opens a window, or a dialog, as the person does, of a program with this name.
opens() { hyprctl eval "hl.exec_cmd('python3 /mgem/tests/made_up_program.py $2 \"$1\"')" > /dev/null; }
own() { opens "window $1" "${2:-own}"; }
dialog() { opens "dialog $1" "${2:-own}"; }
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
    sed -i 's/\["till"\] = [0-9.]*/["till"] = 1/g' "$XDG_RUNTIME_DIR/mgem-places.lua"
    hyprctl reload config-only > /dev/null; sleep 0.8
}
# Notes each window that has the keyboard from now on, for `had`.
watch() {
    : > /tmp/had
    python3 -c '
import os, socket
events = socket.socket(socket.AF_UNIX)
events.connect(os.environ["XDG_RUNTIME_DIR"] + "/hypr/" + os.environ["HYPRLAND_INSTANCE_SIGNATURE"] + "/.socket2.sock")
for line in events.makefile(errors="replace"):
    if line.startswith("activewindow>>") and line.count(",") and line.strip() != "activewindow>>,":
        with open("/tmp/had", "a") as had:
            print(line.strip().split(",", 1)[1], file=had)
' &
    sleep 0.4
}
had() { uniq /tmp/had | paste -sd' '; }
picture() { grim "/mgem/.project/tools/check/tmp-layout-programs-$1.png"; }

order() {
    program slow "wait 2.5" "window Slow"
    program middle "wait 1.2" "window Middle"
    program quick "window Quick"
    layout slow middle quick
    watch
    check "it is said that it was done" "$(mgem layout Work; echo $?)" 0
    check "each program is waited for a minute" "$(python3 - "$XDG_RUNTIME_DIR/mgem-places.lua" << 'EOF'
import re, sys
text = open(sys.argv[1]).read()
born, till = ([float(one) for one in re.findall(rf'\["{key}"\] = ([0-9.]+)', text)] for key in ("born", "till"))
print([round(end - start) for start, end in zip(born, till)])
EOF
    )" "[60, 60, 60]"
    check "the workspace is in Strip" "$(mgem mode), $(mgem layout)" "strip, Work"
    check "its places are kept" "$(grep -c '"sign"' "$XDG_RUNTIME_DIR/mgem-places.lua")" 1
    await Quick; check "the quickest fills the screen" "$(row 2)" "Quick 1258"
    await Middle; check "the next stands before it" "$(row 2)" "Middle 517, Quick 729"
    await Slow; check "the slowest is first" "$(row 2)" "Slow 496, Middle 306, Quick 432"
    check "the first that opened has the keyboard, and no other had it" "$(used), $(had)" "Quick, Quick"
    picture order
    expire
    check "after the time nothing is kept" "$(grep -c '"sign"' "$XDG_RUNTIME_DIR/mgem-places.lua")" 0
}

wiped() {
    program browser wipe "wait 1.5" "window Browser"
    program middle "wait 0.7" "window Middle"
    program quick "window Quick"
    layout browser middle quick
    mgem layout Work
    await Quick; await Middle; await Browser
    local process
    process=$(hyprctl -j clients | jq '.[] | select(.title == "Browser") | .pid')
    check "its mark is gone" "$(tr '\0' '\n' < "/proc/$process/environ" | grep .)" "eatures=One,Two"
    check "it is first all the same" "$(row 2)" "Browser 496, Middle 306, Quick 432"
}

popup() {
    program browser wipe "wait 30" "window Late"
    layout browser "" ""
    go 4; mgem mode strip; opens 'wipe" "window Before" "wait 3" "dialog Popup' browser; await Before
    go 3; mgem layout Work; go 4
    await Popup
    check "a small window of one from before stays where it is" "$(small), $(used)" "Popup on 4, Popup"
}

marked() {
    # Its class is not the name of its file, so that only the mark tells.
    wrap="env -u XDG_RUNTIME_DIR WAYLAND_DISPLAY=$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY "
    program other "window Other"
    sed -i 's/ other / unlike /' ~/.local/share/applications/other.desktop
    wrap=
    program quick "window Quick"
    layout "" other quick
    mgem layout Work
    await Quick; await Other
    check "a mark counts without the other variables" "$(row 2 | tr -d '0-9 ')" "Other,Quick"
    own Mine; await Mine
    check "and the free place before it stays free" "$(row 2 | tr -d '0-9 ')" "Mine,Other,Quick"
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
    check "with a window in a grid nothing starts" \
        "$(titles), $(cat /tmp/said)" "Mine, mgem: Layouts are for a workspace in Strip."
    mgem mode strip; sleep 0.5
    mgem layout Work; sleep 1
    check "nor in Strip" "$(titles), $(mgem layout)" "Mine, Work"
    act "window.close()"; go 3
    dialog Small own; await Small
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
    program two "wait 1.2" "window One" "wait 1.5" "window Two"
    layout splash login two
    mgem layout Work
    await Splash 0.2
    check "a splash screen takes no place" "$(small)" "Splash on 2"
    go 3
    await Inside 1
    check "each program has its place, a second window comes last" \
        "$(row 2 | sed 's/ [0-9][0-9]*//g')" "Real, Inside, One, Two"
    check "the widths are those of the places" "$(row 2 | grep -o '[0-9]*' | head -3 | paste -sd' ')" "496 306 432"
    check "nothing came here" "$(row 3) $(place)" " 3"
}

single() {
    program one --single "wait 0.4" "window Shared"
    program quick "window Quick"
    layout one quick one
    go 4; mgem mode strip
    hyprctl eval "hl.exec_cmd('python3 /mgem/tests/made_up_program.py --single one \"window Before\"')" > /dev/null; await Before
    go 2
    # The process from before takes its own steps again, as its first start said.
    watch; mgem layout Work; sleep 3
    check "the old process fills both places" "$(row 2 | sed 's/ [0-9][0-9]*//g')" "Before, Quick, Before"
    check "one window has had the keyboard" "$(had | wc -w)" 1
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
    check "one of them has the keyboard then" "$(used | grep -c "Slow\|Middle\|Quick")" 1
    act "focus({ window = 'title:^Middle$' })"; sleep 0.5
    check "and the one that the person goes to" "$(used)" Middle
}

apart() {
    program slow "wait 2.5" "window Slow"
    program quick "wait 1.5" "window Quick"
    layout slow "" quick; go 3
    # Hyprland gives it to an empty workspace of its own accord.
    go 2; mgem layout Work; go 3; watch
    await Slow
    check "an empty workspace stays in view" "$(place), $(row 2 | tr -d '0-9 '), $(had)" "3, Slow,Quick, "
    act "window.close({ window = 'title:Slow' })"; act "window.close({ window = 'title:Quick' })"
    program slow2 "wait 4.5" "window Slow"
    program quick2 "wait 3.5" "window Quick"
    layout slow2 "" quick2; mgem layout Work; go 3
    # When the settings with the layout are read, what is known of the desktop is lost. So it is the click that counts.
    sleep 1.5
    touched() { grep -o '"touched"\] = [0-9.]*' "$XDG_RUNTIME_DIR/mgem-places.lua"; }
    before="$(touched)"; point 640 500; click; sleep 0.5
    check "a click on the desktop is noted" "$([ "$(touched)" != "$before" ] && echo yes)" yes
    : > /tmp/had
    await Slow
    check "so does one whose desktop was clicked" "$(place), $(row 2 | tr -d '0-9 '), $(had)" "3, Slow,Quick, "
    act "window.close({ window = 'title:Slow' })"; act "window.close({ window = 'title:Quick' })"
    go 2; mgem layout Work; go 3; own Mine; await Mine
    await Slow
    lua 'for _, window in ipairs(hl.get_windows()) do if window.title == "Quick" then mgem.switching.go(window.address) end end' 0.8
    check "going to a window from there leads to it" "$(place) $(used)" "2 Quick"
    act "window.close({ window = 'title:Slow' })"; act "window.close({ window = 'title:Quick' })"
    mgem layout Work; go 3
    check "a window there has the keyboard" "$(used)" Mine
    go 2; await Quick
    check "back in time, the first that opens gets it all the same" "$(used)" Quick
}

gone() {
    program quick "window Quick"
    program slow "wait 4" "window Slow"
    layout slow "" quick
    mgem layout Work; await Quick
    act "window.move({ workspace = 3, follow = false })" 0.8
    check "one that is sent away is let go" "$(place), $(row 3), $(row 2)" "2, Quick 1258, "
    await Slow
    check "it leaves the next one its turn no more" "$(place), $(row 2), $(used)" "2, Slow 1258, "
    act "window.move({ workspace = 2, follow = false, window = 'title:Quick' })" 0.8
    check "and has no place when it comes back" \
        "$(hyprctl -j clients | jq -r '.[] | select(.title == "Quick") | .tags[]' | grep -c spot)" 0
    act "window.close({ window = 'title:Slow' })"; act "window.close({ window = 'title:Quick' })"
    mgem layout Work; await Quick
    lua 'mgem.hiding.hide()' 0.8
    check "one that is hidden stays that" "$(place), $(row 2), $(row special:mgem-hidden | cut -d' ' -f1)" "2, , Quick"
    act "exec_cmd('true')" 4
    act "window.close({ window = 'title:Slow' })"
    program other "window Other"
    layout "" other ""
    check "a workspace with none but a hidden one is free" "$(mgem layout Work; await Other; row 2)" "Other 1258"
}

box() {
    program quick "wait 1" "window Quick"
    program slow "wait 2" "window Slow"
    layout slow "" quick
    dialog Password asks; await Password
    check "a password box has the keyboard" "$(used)" Password
    watch; mgem layout Work; await Slow
    check "and keeps it while the programs open" \
        "$(used), $(had | grep -c "Slow\|Quick"), $(row 2 | tr -d '0-9 ')" "Password, 0, Slow,Quick"
    go 3
    program login "wait 0.5" "dialog Login" "wait 2" "window Inside" "close Login"
    layout login "" ""; go 3
    mgem layout Work; await Login
    check "a login gets it where nobody has it" "$(used)" Login
    await Inside
    check "and then the window has it" "$(used) $(row 3)" "Inside Inside 1258"
    act "window.close({ window = 'title:Inside' })"
    program asks "window Asks" "wait 1.5" "dialog Question"
    layout asks "" ""; go 3; mgem layout Work; await Question
    check "a dialog gets it from its own program" "$(used)" Question
    program mail "window Mail"
    program late "wait 1.5" "dialog Late"
    layout mail late ""; go 5; mgem layout Work; point 640 380; await Late
    check "nor does one of another program, under the pointer" "$(used)" Mail
    act "window.close({ window = 'title:Mail' })"; act "window.close({ window = 'title:Late' })"
    layout login "" ""; go 4; mgem layout Work; go 5; : > /tmp/had; await Login
    check "but not on another workspace" "$(place), $(used), $(had)" "5, , "
}

whole() {
    program quick "window Quick"
    program slow "wait 2.5" "window Slow"
    layout slow "" quick
    mgem layout Work; await Quick 0.3
    lua 'mgem.fullscreen.whole()' 0.5; watch
    await Slow
    check "one that opens under the full screen has no keyboard" \
        "$(used) $(hyprctl -j activewindow | jq .fullscreen) $(had)" "Quick 2 "
    check "and leaves the other one the whole screen" "$(hyprctl -j activewindow | jq -c .size)" "[1280,720]"
    lua 'mgem.fullscreen.whole()' 0.8
    check "and is in its place after it" "$(row 2)" "Slow 665, Quick 581"
    program asks "window Asks" "wait 2" "dialog Question"
    layout asks "" ""; go 3; mgem layout Work; await Asks 0.3
    lua 'mgem.fullscreen.whole()' 0.5
    await Question
    check "nor has a dialog of the program that fills it" "$(used) $(hyprctl -j activewindow | jq .fullscreen)" "Asks 2"
}

keyboard() {
    program quick "wait 1" "window Quick"
    program slow "wait 2" "window Slow"
    layout slow "" quick
    watch; mgem layout Work
    mgem launch; await Quick; await Slow
    check "the launcher keeps it" \
        "$(hyprctl repl 'return dofile("/usr/share/mgem/hypr/windows.lua").keyboard_taken()'), $(used), $(had)" "true, , "
    type -k Escape; sleep 0.8
    check "and once it is closed one of them has it" "$(used | grep -c "Slow\|Quick")" 1
    act "window.close({ window = 'title:Slow' })"; act "window.close({ window = 'title:Quick' })"
    mgem layout Work; point 640 500; click; : > /tmp/had
    await Slow
    check "so does the desktop once it is clicked" "$(had)" ""
    act "window.close({ window = 'title:Slow' })"; act "window.close({ window = 'title:Quick' })"
    change '. + {"clickFocus": false}'
    go 3; own Mine; await Mine; go 2
    dialog Password asks; await Password
    point 640 380; sleep 0.3; act "focus({ window = 'title:Password' })"
    mgem layout Work; point 645 380; sleep 0.2; act "focus({ window = 'title:Password' })"; : > /tmp/had
    await Slow
    check "a box keeps it where the keyboard follows the pointer" "$(used) $(had | grep -c "Slow\|Quick")" "Password 0"
}

other() {
    program one "wait 2" "window One"
    program two "wait 2.6" "window Two"
    program three "wait 0.2" "window Three"
    echo '{"stripLayouts": [{"name": "Work", "widths": [40, 25, 35], "programs": ["one", "two", ""]},
        {"name": "Other", "widths": [30, 30, 40], "programs": ["", "three", ""]}]}' > "$settings"; sleep 1.5
    go 2; mgem layout Work; mgem layout Other; go 3; watch
    await Two
    check "what the first layout started opens there too" \
        "$(place), $(row 3), $(row 2 | grep -o "One\|Two\|Three" | sort | paste -sd' ')" "3, , One Three Two"
    check "without the keyboard" "$(had)" ""
    go 4; mgem layout Work; mgem mode grid; go 3; : > /tmp/had
    sleep 4
    check "so does what was started before another mode" \
        "$(place), $(row 3), $(row 4 | grep -o "One\|Two" | sort | paste -sd' '), $(had)" "3, , One Two, "
}

hand() {
    program slow "wait 3" "window Slow"
    program quick "window Quick"
    layout slow "" quick
    mgem layout Work; await Quick; go 3
    own Same slow; await Same
    check "the same program started by hand opens where the person is" "$(row 3), $(used)" "Same 1258, Same"
    await Slow
    check "and that of the layout has its place" "$(row 2)" "Slow 665, Quick 581"
    echo 'return { ["2"] = { layout = "x" } }' > "$XDG_RUNTIME_DIR/mgem-places.lua"
    hyprctl reload config-only > /dev/null; sleep 0.8
    go 4; mgem mode strip; mgem layout Plain; own A; await A; own B; await B
    change '.stripLayouts[1].widths = [70, 30]'
    check "a file of another form does not stop the strips" "$(row 4)" "A 877, B 369"
    check "and is put away" \
        "$(grep -c layout "$XDG_RUNTIME_DIR/mgem-places.lua"), $(grep -c "of another form" /tmp/hyprland.log)" "0, 1"
}

twice() {
    program slow "wait 1.5" "window Slow"
    program quick "wait 0.8" "window Quick"
    layout slow "" quick
    mgem layout Work; mgem layout Work
    change '.stripLayouts[0].name = "Renamed" | .stripUses[].layout = "Renamed"' 0.4
    mgem layout Renamed
    await Slow; sleep 0.8
    check "used twice, and by a new name, it starts once" "$(titles)" "Quick Slow"
    change '.stripLayouts[0].name = "Work" | .stripUses[].layout = "Work"'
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
    check "one without its environment is like any other, one in a sandbox is known" "$(row 2)" "Bare 665, Boxed 581"
    sleep 2.2
    check "one notice says what is not there" \
        "$(jq -c '[.notices[] | [.title, .text]]' ~/.local/state/mgem/notices.json)" \
        '[["Layouts","gone is not installed, so its place stays free."]]'
    own Mine; await Mine
    check "its own place stays that of its program" "$(row 2)" "Bare 496, Boxed 433, Mine 305"
}

locked() {
    program slow "wait 2" "window Slow"
    program quick "wait 1" "window Quick"
    layout slow "" quick
    mgem layout Work
    mgem-lock wait; sleep 4
    check "they open behind the lock" "$(row 2)" "Slow 665, Quick 581"
    type "open sesame" -k Return; sleep 2
    check "one of them has the keyboard after it" \
        "$(hyprctl -j locked | jq .locked) $(used | grep -c "Slow\|Quick")" "false 1"
}

# The windows that are in stacks.
stacked() { hyprctl -j clients | jq -r '[.[] | select(.grouped != []) | .title] | sort | join(" ")'; }

stack() {
    program slow "wait 6" "window Slow"
    program quick "wait 5" "window Quick"
    layout slow "" quick
    go 3; mgem mode strip; own One; await One; own Two; await Two; lua 'mgem.stacks.move("left")' 0.6
    go 2; mgem layout Work; go 3; watch
    await Slow
    check "a stack on another workspace keeps the keyboard throughout" "$(used), $(had), $(stacked)" "Two, , One Two"
    check "and the windows are where they belong" "$(row 2)" "Slow 665, Quick 581"
    own Three; await Three
    check "what the person opens goes into the stack as ever" "$(used), $(stacked)" "Three, One Three Two"
    go 2; act "focus({ window = 'title:^Quick$' })"; lua 'mgem.stacks.move("left")' 0.8
    check "and a window of the layout can be stacked" "$(stacked)" "One Quick Slow Three Two"
    go 4; mgem layout Work
    own Four; await Four 0.3; own Five; await Five 0.3; lua 'mgem.stacks.move("left")' 0.6
    act "window.close({ window = 'title:^Quick$' })"; act "window.close({ window = 'title:^Slow$' })"; : > /tmp/had
    await Slow
    check "so does a stack on the workspace of the layout" "$(used), $(had), $(stacked)" "Five, , Five Four One Three Two"
    check "with the windows beside it" "$(row 4 | sed 's/ [0-9][0-9]*//g')" "Slow, Four, Five, Quick"
    act "window.close({ window = 'title:^Quick$' })"; act "window.close({ window = 'title:^Slow$' })"
    go 6; mgem mode strip; own Six; await Six; lua 'mgem.stacks.toggle()'
    go 5; mgem layout Work; go 6; : > /tmp/had
    await Slow
    check "and one of a single window" "$(used), $(had), $(row 6), $(row 5)" "Six, , Six 1258, Slow 665, Quick 581"
}

kept() {
    program slow "wait 3" "window Slow"
    program quick "wait 1" "window Quick"
    layout slow "" quick
    change '. + {"stacksStay": true}'
    remembers() { grep -o '\["[0-9]*"\]' "$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/mgem-stacks.lua"; }
    leave_stack() { go "$1"; mgem mode strip; own Mine; await Mine; lua 'mgem.stacks.toggle()'; act "window.close()" 0.8; }
    leave_stack 2
    check "the workspace remembers a stack" "$(remembers)" '["2"]'
    mgem layout Work; await Quick
    check "the layout takes its place" "$(used), $(stacked), $(remembers), $(row 2)" "Quick, , , Quick 1258"
    await Slow
    act "window.close({ window = 'title:Slow' })"; act "window.close({ window = 'title:Quick' })"
    leave_stack 4
    mgem layout Work; go 3; own Other; await Other
    await Slow; go 4 0.8
    check "also when the person comes to it later" "$(stacked), $(remembers), $(row 4)" ", , Slow 665, Quick 581"
}

hidden() {
    program main "hide" "wait 1.5" "window Main" "wait 1" "window Extra"
    program vault "hide" "wait 1.5" "dialog Login" "wait 1.5" "window Vault" "close Login"
    layout main vault ""
    go 3; own Mine; await Mine
    go 2; mgem layout Work; go 3; watch
    await Login
    check "a login of a program that hides its environment opens with its layout" "$(small)" "Login on 2"
    await Vault; await Extra
    check "so do the windows after the first" "$(row 2 | sed 's/ [0-9][0-9]*//g'), $(row 3)" "Main, Vault, Extra, Mine 1258"
    check "and the person keeps the keyboard" "$(place) $(used), $(had)" "3 Mine, "
}

before() {
    program old --single "window Old" "wait 1" "window Older"
    program slow "wait 30" "window Slow"
    layout old slow ""
    go 4; mgem mode strip
    hyprctl eval "hl.exec_cmd('python3 /mgem/tests/made_up_program.py --single old \"window Old\" \"wait 1\" \"window Older\"')" > /dev/null
    await Older
    go 3; opens 'wait 7" "dialog Ask' slow
    own Mine; await Mine
    go 2; mgem layout Work; go 3; watch
    sleep 3
    check "both windows of a process from before open with the layout" \
        "$(row 2 | sed 's/ [0-9][0-9]*//g'), $(row 3), $(used), $(had)" "Old, Older, Mine 1258, Mine, "
    await Ask
    check "a dialog of one from before does not" "$(small), $(used)" "Ask on 3, Ask"
    act "window.close({ window = 'title:Ask' })"
    hyprctl eval "hl.exec_cmd('python3 /mgem/tests/made_up_program.py --single old')" > /dev/null; sleep 2.5
    check "nor what the person opens in it later" "$(row 3 | grep -o Old | wc -l), $(used)" "2, Older"
}

reload() {
    program slow "wait 2.5" "window Slow"
    program quick "window Quick"
    layout slow quick ""
    mgem layout Work; await Quick 0.2
    hyprctl reload config-only > /dev/null
    await Slow
    check "the places outlast it" "$(row 2)" "Slow 770, Quick 476"
    check "and the keyboard stays with the first that opened" "$(used)" Quick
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
    keep() { sleep 0.8; type -M ctrl s -m ctrl; sleep 0.8; }
    # From the list past the five buttons to the borders, and on to the windows.
    type -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab
    type -k Right -k Return; sleep 0.8; type "bana"; picture choice; type -k Return; sleep 0.8
    check "a program is not saved at once" "$(saved)" '[[40,25,35],["","","gone"]]'
    keep
    check "by keys the second place gets a program" "$(saved)" '[[40,25,35],["","banana","gone"]]'
    type -k Left -k Return; sleep 0.8; type "the app" -k Return; keep
    check "and the first" "$(saved)" '[[40,25,35],["apple","banana","gone"]]'
    picture window-programs
    # Past Program... and Split.
    type -k Tab -k Tab -k Tab -k space; keep
    check "a place moves with its program" "$(saved)" '[[25,40,35],["banana","apple","gone"]]'
    # Both arrows can be used in the middle.
    type -M shift -k Tab -k Tab -k Tab -k Tab -m shift; type -k Right -k Return; sleep 0.8; type -k Return; keep
    check "\"No program\" takes one away" "$(saved)" '[[25,40,35],["banana","apple",""]]'
    act "focus({ window = 'class:mgem-layout' })"
    mgem layout Work; await Apple
    check "with this window alone there the programs start" \
        "$(row 2 | sed 's/ [0-9][0-9]*//g')" "Banana, Apple, Layouts"
}

menu() {
    program apple "window Apple"
    program banana "wait 0.5" "window Banana"
    layout apple "" banana; go 3
    dialog Small own; await Small
    point 140 14; click; type -M shift -k l -m shift -k Return; sleep 0.4; picture menu
    type -k w -k Return; await Banana
    check "the menu starts them where Strip was not chosen" "$(mgem mode), $(row 3)" "strip, Apple 665, Banana 581"
    point 140 14; click; type -M shift -k l -m shift -k Return; sleep 0.3; type -k s -k Return; sleep 1.2; picture save
    type -M ctrl a -m ctrl; type Mine; type -k Tab -k Tab -k space; sleep 1.5; picture saved
    check "a layout can be saved with the programs of the windows" \
        "$(jq -c '.stripLayouts[] | select(.name == "Mine")' "$settings")" '{"name":"Mine","widths":[53,47],"programs":["apple","banana"]}'
}

case "${1:-}" in
    order | wiped | popup | marked | free | full | late | first | single | away | apart | gone | box | whole | keyboard | \
        other | hand | twice | missing | locked | window | menu | stack | kept | hidden | before | reload) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
