#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the saved layouts of Strip in a real MGEM session. Runs inside a session on a screen of 1280 x 720 at
# scale 1, started by "dev session", which gives it "point", "click", "drag" and "type". The parts do not depend on each
# other and can run in sessions side by side:
#   strip_layouts.sh use       a layout for the windows that are open, another one and none, by command and by key
#   strip_layouts.sh more      more windows than the layout has places
#   strip_layouts.sh fewer     fewer of them, as they close, float and come back
#   strip_layouts.sh hand      widths made by hand, windows that change places, one that fills the screen
#   strip_layouts.sh edit      the window: a border, a number, places, a new name, a copy, deleting
#   strip_layouts.sh keyboard  the window without the mouse
#   strip_layouts.sh unsaved   changes that are not saved, and what asks about them
#   strip_layouts.sh button    the button Close, with changes that are not saved and without a layout
#   strip_layouts.sh closed    the same when the window is closed, and after a reload of MGEM
#   strip_layouts.sh elsewhere the same when another program changes or deletes the layout
#   strip_layouts.sh key       the button that leads to the key of a layout
#   strip_layouts.sh delete    a layout goes, with its key
#   strip_layouts.sh save      what is on the screen as a new layout, from the menu and from the window
#   strip_layouts.sh view      the View menu
#   strip_layouts.sh none      no layout, the window and other modes from there
#   strip_layouts.sh gone      the chosen layout is taken away by another program
#   strip_layouts.sh sizes     the window with large letters, and as small as it can be
#   strip_layouts.sh quiet     no window gets the keyboard for its width
#   strip_layouts.sh busy      widths while the launcher or the lock has the keyboard
#   strip_layouts.sh keep      a new start of mgem-shell, a reload and another mode
#   strip_layouts.sh screens   a second screen, which exists only in memory, a turned one and a narrow window
#   strip_layouts.sh stacks    a stack is one place
#   strip_layouts.sh frame     what mgem-frame is asked for that does not fit, and what is said without it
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
layouts='"stripLayouts": [{"name": "Code", "widths": [40, 25, 35]}, {"name": "Halves", "widths": [50, 50]},
    {"name": "It'"'"'s \"one\" $x", "widths": [70, 30]}]'
# Uses a layout on workspace 2, or only has them saved.
begin() {
    look "{$layouts, \"stripUses\": [${1:+{\"name\": \"2\", \"layout\": \"$1\"\}}]}"
    act 'focus({ workspace = 2 })'
}
saved() { jq -c "$1" "$settings"; }
# Prints the windows of a workspace from left to right, each with where it is: "name left+width".
row() {
    hyprctl -j clients | jq -r --arg name "$1" '[.[] | select(.workspace.name == $name and (.floating | not)
        and (.grouped == [] or .visible))]
        | sort_by(.at) | map("\(.title) \(.at[0])+\(.size[0])") | join(", ")'
}
widths() { row "$1" | grep -o '+[0-9]*' | tr -d + | paste -sd' '; }
# Takes the window out of a strip, to the place and the size that it has elsewhere.
afloat() {
    if [ "$(hyprctl -j clients | jq '.[] | select(.class == "mgem-layout") | .floating')" = false ]; then
        lua "local window = hl.get_window('class:mgem-layout')
            hl.dispatch(hl.dsp.window.float({ action = 'enable', window = window }))
            hl.dispatch(hl.dsp.window.resize({ x = 896, y = 644, window = window }))
            hl.dispatch(hl.dsp.window.move({ x = 192, y = 56, window = window }))" 1
        x=192 y=56
    fi
}

# Starts mgem-layout and finds its window, which floats at its usual size beside what it changes.
window() {
    x=""
    mgem-layout >> /tmp/layout.log 2>&1 &
    for _ in $(seq 60); do
        read -r x y < <(hyprctl -j clients | jq -r '.[]
            | select(.class == "mgem-layout" and .title == "Layouts") | .at | join(" ")')
        [ -n "${x:-}" ] && break
        sleep 0.1
    done
    sleep 1
    afloat
}
at() { point $((x + $1)) $((y + $2)); click; sleep "${3:-0.3}"; }
titles() {
    hyprctl -j clients | jq -r '[.[] | select(.class | test("mgem-(layout|shell)")).title] | sort | join(", ")'
}

use() {
    echo '{"own": [{"keys": ["SUPER + ALT + 2"], "command": "mgem layout '"'Halves'"'"}]}' \
        > ~/.config/mgem/shortcuts.json
    begin
    open a b c
    check "without a layout two share the screen" "$(widths 2)" "623 623 623"
    check "there is none" "$(mgem layout)" ""
    mgem layout Code; sleep 1.2
    check "the windows that are open take the widths, which fill the screen" "$(row 2)" "a 11+496, b 519+306, c 837+432"
    check "it is told" "$(mgem layout)" Code
    mgem layout "It's \"one\" \$x"; sleep 1.2
    check "another one, with a name of odd letters" "$(widths 2)" "877 369 877"
    check "which leaves no window cut" "$(row 2)" "a -878+877, b 11+369, c 392+877"
    type -M logo -M alt -k 2 -m alt -m logo; sleep 1.2
    check "a key uses one" "$(widths 2), $(mgem layout)" "623 623 623, Halves"
    mgem layout Code; sleep 1.2
    mgem layout --none; sleep 1.2
    check "and none is as before" "$(widths 2), $(mgem layout)" "623 623 623, "
    check "a name without a layout" "$(mgem layout Gone 2>&1)" 'mgem: There is no layout "Gone".'
    act 'focus({ workspace = 1 })'
    check "nor does a desktop take one" "$(mgem layout Code 2>&1)" "mgem: Layouts are for a workspace in Strip."
}

more() {
    begin Code
    open a b c
    check "windows that open take the places" "$(row 2)" "a 11+496, b 519+306, c 837+432"
    open d
    check "a fourth has the first width, and three are whole" "$(row 2)" "a -497+496, b 11+306, c 329+432, d 773+496"
    open e
    check "a fifth the second" "$(row 2)" "a -815+497, b -307+306, c 11+432, d 455+497, e 964+305"
    to a
    check "from the start as well" "$(row 2)" "a 11+496, b 519+306, c 837+432, d 1281+496, e 1789+306"
    open f
    check "one that opens between others takes the place there" "$(row 2)" \
        "a 11+496, f 519+306, b 837+432, c 1281+496, d 1789+306, e 2107+432"
}

fewer() {
    begin Code
    open a
    check "one fills the screen" "$(row 2)" "a 11+1258"
    open b
    check "two share it by the first two widths" "$(row 2)" "a 11+770, b 793+476"
    open c
    act 'window.close()'
    check "also when a third goes" "$(row 2)" "a 11+770, b 793+476"
    open c
    to a; act 'window.close()' 0.8
    check "the others move up when the first goes" "$(row 2)" "b 11+770, c 793+476"
    open d
    to c
    act 'window.float({ action = "toggle" })' 0.8
    check "and when one floats" "$(row 2 | tr -d 'bd ' | tr '+' ' ')" "11 770,793 476"
    act 'window.float({ action = "toggle" })' 0.8
    check "it comes back to a place" "$(widths 2)" "496 306 432"
    act 'window.move({ workspace = 3, follow = false })' 0.8
    check "one goes to another workspace" "$(widths 2)" "770 476"
    act 'focus({ workspace = 3 })'; act 'window.move({ workspace = 2, follow = false })' 0.8
    check "and comes back" "$(widths 2)" "496 306 432"
}

hand() {
    begin Code
    open a b c
    to a
    act 'window.resize({ x = 100, y = 0, relative = true })'
    check "one is made wider by hand" "$(widths 2)" "596 305 433"
    hyprctl reload config-only > /dev/null; sleep 1
    check "which holds when the settings are read again" "$(widths 2)" "596 305 433"
    check "and leaves the layout alone" "$(saved '.stripLayouts[0].widths')" "[40,25,35]"
    type -M logo -k w -m logo; sleep 0.6
    check "Super+W gives the widths of the layout" "$(row 2)" "a 11+496, b 519+306, c 837+432"
    act 'window.resize({ x = 100, y = 0, relative = true })'
    mgem layout Code; sleep 0.8
    check "and so does choosing it again" "$(row 2)" "a 11+496, b 519+306, c 837+432"
    # Hyprland puts a window under its neighbour, then under the next, and at the end by itself.
    type -M logo -M shift -k l -m shift -m logo; sleep 0.6
    check "two above each other are one place" "$(row 2)" "b 11+770, a 11+770, c 793+476"
    type -M logo -M shift -k l -m shift -m logo; sleep 0.6
    type -M logo -M shift -k l -m shift -m logo; sleep 0.6
    check "a window that goes past others takes the width there" "$(row 2)" "b 11+496, c 519+306, a 837+432"
    # With Super held, the last one goes to the left edge of the first.
    type -M logo -s 2500 -m logo &
    sleep 0.6
    drag 1050 400 40 400; wait $!; sleep 0.6
    check "one that is dragged elsewhere changes the places too" "$(row 2)" "a 11+496, b 519+306, c 837+432"
    act 'window.fullscreen({ mode = "fullscreen" })' 0.8
    mgem layout Halves; sleep 1.2
    check "one that fills the screen goes on" "$(hyprctl -j activewindow | jq -r '"\(.title) \(.fullscreen)"')" "a 2"
    act 'window.fullscreen({ mode = "fullscreen" })' 1
    check "and all have the new widths after it" "$(widths 2)" "623 623 623"
}

# Saves what was changed in the window.
store() { type -M ctrl s -m ctrl; sleep 1; }
# Moves the first border from a percent, by default 40, of the 580 units of the picture 10 percent to the right.
wider() { local at=$((x + 294 + ${1:-40} * 58 / 10)); drag $at $((y + 235)) $((at + 58)) $((y + 235)); }

edit() {
    begin Code
    open a b c
    window
    check "the one in use is chosen" "$(mgem layout), $(titles)" "Code, Layouts"
    grim /mgem/.project/tools/check/tmp-layout-window.png
    wider; sleep 0.8
    grim /mgem/.project/tools/check/tmp-layout-unsaved.png
    check "a border that is moved is only tried in the picture" "$(saved '.stripLayouts[0].widths'), $(row 2)" \
        "[40,25,35], a 11+496, b 519+306, c 837+432"
    store
    check "saved, it gives to one side what it takes from the other" "$(saved '.stripLayouts[0].widths')" "[50,15,35]"
    check "and the windows follow" "$(row 2)" "a 11+623, b 646+179, c 837+432"
    at 310 469; type -M ctrl a -m ctrl; type 30; sleep 0.3
    type -k Escape; store
    check "Escape puts a number back and leaves the window" \
        "$(saved '.stripLayouts[0].widths'), $(titles)" "[50,15,35], Layouts"
    at 310 469; type -M ctrl a -m ctrl; type 30 -k Return; store
    check "Return takes it" "$(saved '.stripLayouts[0].widths'), $(widths 2)" "[30,35,35], 369 433 432"
    at 310 469; type -M ctrl a -m ctrl; type 40; store
    check "and so does saving" "$(saved '.stripLayouts[0].widths')" "[40,25,35]"
    at 310 469; type -M ctrl a -m ctrl; type 30 -k Return; store
    at 537 471; store
    check "one place more" "$(saved '.stripLayouts[0].widths'), $(widths 2)" "[23,26,26,25], 377 429 428"
    at 659 471; store
    check "one less" "$(saved '.stripLayouts[0].widths')" "[31,35,34]"
    at 677 471
    # The button Save.
    at 765 56 1.2
    check "equal parts" "$(saved '.stripLayouts[0].widths')" "[34,33,33]"
    at 617 615 1.2
    check "it is used on another workspace too, which is told" \
        "$(saved '.stripUses')" '[{"name":"2","layout":"Code"},{"name":"5","layout":"Code"}]'
    grim /mgem/.project/tools/check/tmp-layout-note.png
    at 617 615 1.2
    check "and no longer" "$(saved '.stripUses')" '[{"name":"2","layout":"Code"}]'
}

keyboard() {
    begin Code
    echo '{"own": [{"keys": ["SUPER + ALT + 1"], "command": "mgem layout '"'Code'"'"}]}' > ~/.config/mgem/shortcuts.json
    window
    type -k F2; sleep 0.8; type -M ctrl a -m ctrl; type Halves -k Return; sleep 1.5
    check "a name that another has is asked for again" "$(titles)" "Layouts, Rename"
    type -M ctrl a -m ctrl; type "My code" -k Return; sleep 1.2
    check "a new name holds for the workspace" \
        "$(saved '[.stripLayouts[0].name, .stripUses[0].layout]')" '["My code","My code"]'
    check "and for the key" \
        "$(jq -c .own ~/.config/mgem/shortcuts.json)" \
        "[{\"keys\":[\"SUPER + ALT + 1\"],\"command\":\"mgem layout 'My code'\"}]"
    type -M ctrl d -m ctrl; sleep 0.8
    check "a copy" "$(saved '.stripLayouts[-1]')" '{"name":"My code 2","widths":[40,25,35]}'
    type -k Up; sleep 0.3; type -M ctrl d -m ctrl; sleep 0.8
    check "the arrows go through the list" "$(saved '.stripLayouts[-1].widths')" "[70,30]"
    type -M ctrl n -m ctrl; sleep 0.8
    check "a new one" "$(saved '.stripLayouts[-1]')" '{"name":"Layout 1","widths":[50,50]}'
    # From the list over the five buttons under it to the border.
    type -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Right -k Right -k Right; store
    check "a border moves with the arrows" "$(saved '.stripLayouts[-1].widths')" "[53,47]"
    # Over the windows and the five buttons that can be used for the first place.
    type -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab; type -M ctrl a -m ctrl; type 60 -k Tab; store
    check "Tab takes a number that was typed" "$(saved '.stripLayouts[-1].widths')" "[60,40]"
    type -k Escape; sleep 0.8
    check "Escape closes the window" "$(titles)" ""
}

key() {
    press() { type -M logo -M alt -k "$1" -m alt -m logo; }
    begin
    window
    type -k End; sleep 0.4
    at 434 560 3
    check "for a layout without a key Shortcuts opens" "$(hyprctl -j activewindow | jq -r .class)" mgem-shortcuts
    grim /mgem/.project/tools/check/tmp-layout-key-wait.png
    press 8; sleep 1
    own() { jq -c '.own | map(.keys)' ~/.config/mgem/shortcuts.json; }
    check "and takes the keys at once" "$(own)" '[["SUPER + ALT + 8"]]'
    check "for this layout, whatever is in its name" "$(jq -r '.own[0].command' ~/.config/mgem/shortcuts.json)" \
        "mgem layout 'It'\\''s \"one\" \$x'"
    act "focus({ window = 'class:mgem-layout' })" 0.8
    grim /mgem/.project/tools/check/tmp-layout-key.png
    at 454 560 2
    check "the next time the window that is open comes to the front" "$(hyprctl -j clients |
        jq '[.[] | select(.class == "mgem-shortcuts")] | length') $(hyprctl -j activewindow | jq -r .class)" "1 mgem-shortcuts"
    press 9; sleep 0.8
    check "one that has a key is only shown" "$(own)" '[["SUPER + ALT + 8"]]'
    grim /mgem/.project/tools/check/tmp-layout-key-there.png
    mgem-shortcuts --layout Gone; sleep 0.8
    grim /mgem/.project/tools/check/tmp-layout-key-gone.png
    press 9; sleep 0.8
    check "one that is not there takes none" "$(own)" '[["SUPER + ALT + 8"]]'
    mgem-shortcuts --layout Code; sleep 0.8
    named() {
        jq -c "(.stripLayouts[] | select(.name == \"$1\")).name = \"$2\"" ~/.config/mgem/settings.json > /tmp/named
        cp /tmp/named ~/.config/mgem/settings.json; sleep 1.3
    }
    named Code Renamed; press 9; sleep 0.8
    check "nor does one that gets another name meanwhile" "$(own)" '[["SUPER + ALT + 8"]]'
    named Renamed Code
    mgem-shortcuts --layout Code; sleep 0.8; press 9; sleep 1
    check "another one has its own" "$(own)" '[["SUPER + ALT + 8"],["SUPER + ALT + 9"]]'
    check "what is no option is refused" "$(mgem-shortcuts Code 2>&1; echo $?)" "mgem-shortcuts [--layout LAYOUT]
2"
}

delete() {
    begin Code
    echo '{"own": [{"keys": ["SUPER + ALT + 1"], "command": "mgem layout '"'Code'"'"}]}' > ~/.config/mgem/shortcuts.json
    window
    type -k End -M ctrl -k Delete -m ctrl; sleep 0.8
    check "deleting asks" "$(titles), $(saved '.stripLayouts | length')" "Delete, Layouts, 3"
    type -k Return; sleep 0.8
    check "and does it" "$(titles), $(saved '.stripLayouts | length')" "Layouts, 2"
    type -k Home; sleep 0.2; type -M ctrl -k Delete -m ctrl; sleep 0.8
    grim /mgem/.project/tools/check/tmp-layout-delete.png
    type -k Return; sleep 1
    check "with what used it and its key" "$(saved .stripUses) $(jq -c .own ~/.config/mgem/shortcuts.json)" "[] []"
}

# What the window that asks about changes is answered. Return is Save, and Escape is Cancel.
dont() { type -k Tab -k Tab -k space; sleep 1; }

unsaved() {
    begin Code
    open a b c
    window
    # Widths, how many layouts there are, and the windows that are open.
    now() { echo "$(saved '.stripLayouts[0].widths') $(saved '.stripLayouts | length') $(titles)"; }
    wider; type -k Escape; sleep 0.8
    check "Escape asks when something is not saved" "$(now)" "[40,25,35] 3 Layouts, Not saved"
    grim /mgem/.project/tools/check/tmp-layout-question.png
    type -k Escape; sleep 0.5
    check "Cancel goes on" "$(now)" "[40,25,35] 3 Layouts"
    at 659 56; type -M ctrl w -m ctrl; sleep 0.8
    check "after \"Undo changes\" there is nothing to ask" "$(now)" "[40,25,35] 3 "
    window; wider; type -M ctrl n -m ctrl; sleep 0.8
    check "a new layout asks first" "$(now)" "[40,25,35] 3 Layouts, Not saved"
    dont
    check "and is made without the changes" "$(now) $(saved '.stripLayouts[-1]')" \
        '[40,25,35] 4 Layouts {"name":"Layout 1","widths":[50,50]}'
    type -k Home; sleep 0.4; wider; type -M ctrl d -m ctrl; sleep 0.8; type -k Return; sleep 1.2
    check "a copy after Save has the changes too" "$(now) $(saved '.stripLayouts[-1]')" \
        '[50,15,35] 5 Layouts {"name":"Code 2","widths":[50,15,35]}'
    check "and the windows follow" "$(widths 2)" "623 179 432"
    # The copy is chosen. One further up in the list:
    wider 50; at 100 50 0.8
    check "another layout asks" "$(now)" "[50,15,35] 5 Layouts, Not saved"
    type -k Return; sleep 1
    check "and Save saves the one that was left" "$(saved '.stripLayouts[-1].widths')" "[60,5,35]"
    at 677 471; type -k F2; sleep 0.8; type -M ctrl a -m ctrl; type First -k Return; sleep 1.2
    check "which is then chosen" "$(saved '[.stripLayouts[].name]')" \
        "[\"First\",\"Halves\",\"It's \\\"one\\\" \$x\",\"Layout 1\",\"Code 2\"]"
    check "a new name does not wait for Save, and the changes do" "$(now)" "[50,15,35] 5 Layouts"
    at 617 615 1.2
    check "nor does a workspace" "$(saved '.stripUses')" '[{"name":"2","layout":"First"},{"name":"5","layout":"First"}]'
    grim /mgem/.project/tools/check/tmp-layout-used-unsaved.png
    store
    check "and they are saved under the new name" "$(saved '.stripLayouts[0]')" '{"name":"First","widths":[34,33,33]}'
    wider 34; store
    at 677 471; at 137 543 1.2
    check "taking over the open windows asks" "$(now)" "[44,23,33] 5 Layouts, Not saved"
    dont
    check "and takes them" "$(now) $(saved '.stripLayouts[-1]')" \
        '[44,23,33] 6 Layouts {"name":"Layout 2","widths":[44,23,33]}'
    at 677 471; type -M ctrl -k Delete -m ctrl; sleep 0.8
    grim /mgem/.project/tools/check/tmp-layout-delete-changed.png
    type -k Return; sleep 1
    check "deleting asks once and takes the changes along" "$(now)" "[44,23,33] 5 Layouts"
}

button() {
    begin Code
    # With the keyboard in the list, the button is the one before it.
    close() { type -M shift -k Tab -m shift -k space; sleep 0.9; }
    window; grim /mgem/.project/tools/check/tmp-layout-close.png
    close; check "Close closes the window" "$(titles)" ""
    window; wider; type -M ctrl w -m ctrl; sleep 0.8; type -k Escape; sleep 0.5
    at 843 57 1
    check "changes that are not saved are asked about" "$(titles)" "Layouts, Not saved"
    grim /mgem/.project/tools/check/tmp-layout-close-asks.png
    dont
    check "and are left" "$(titles) $(saved '.stripLayouts[0].widths')" " [40,25,35]"
    look '{"stripLayouts": []}'
    window; grim /mgem/.project/tools/check/tmp-layout-close-none.png
    close; check "it is there without a layout too" "$(titles)" ""
}

closed() {
    begin Code
    window
    # The keyboard follows the pointer, which stands where the question comes.
    wider; point 640 380; act "window.close({ window = 'class:^mgem-layout$' })" 1
    check "closed from outside the window comes back to ask" "$(titles)" "Layouts, Not saved"
    type -k Escape; sleep 0.5; mgem reload > /dev/null 2>&1; sleep 4
    # The window hears that mgem-shell went, as it should.
    sed -i '/PeerClosedError/d' /tmp/layout.log
    act "focus({ window = 'class:^mgem-layout$' })"; store
    check "Cancel keeps the changes, and so does reloading MGEM" "$(saved '.stripLayouts[0].widths')" "[50,15,35]"
    afloat
    at 310 469; type -M ctrl a -m ctrl; type 30 -M ctrl w -m ctrl; sleep 0.8
    check "a number that is being typed is asked about too" "$(titles)" "Layouts, Not saved"
    dont
    check "\"Don't save\" closes without it" "$(titles) $(saved '.stripLayouts[0].widths')" " [50,15,35]"
    window; wider 50; type -M ctrl w -m ctrl; sleep 0.8; type -k Return; sleep 1.2
    check "Save saves and closes" "$(titles) $(saved '.stripLayouts[0].widths')" " [60,5,35]"
    window; type -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Left; point 640 380
    act "window.close({ window = 'class:^mgem-layout$' })" 1; type -k Return; sleep 1.2
    check "also when it was closed from outside" "$(titles) $(saved '.stripLayouts[0].widths')" " [59,6,35]"
}

elsewhere() {
    local one='{"name": "One", "widths": [40, 25, 35]}' two='{"name": "Two", "widths": [30, 70]}'
    look "{\"stripLayouts\": [$one, $two]}"
    window
    wider; look "{\"stripLayouts\": [{\"name\": \"One\", \"widths\": [20, 80]}, $two]}"
    grim /mgem/.project/tools/check/tmp-layout-changed-elsewhere.png
    store
    check "Save puts the changes in place of those from elsewhere" "$(saved '.stripLayouts[0].widths')" "[50,15,35]"
    at 677 471; look "{\"stripLayouts\": [$one, $two]}"
    at 659 56; wider; store
    check "\"Undo changes\" goes on from those" "$(saved '.stripLayouts[0].widths')" "[50,15,35]"
    at 677 471; look "{\"stripLayouts\": [$two], \"fontSize\": 14}"
    grim /mgem/.project/tools/check/tmp-layout-deleted-elsewhere.png
    check "a layout with changes that is deleted elsewhere does not come back by itself" \
        "$(saved '[.stripLayouts[].name]')" '["Two"]'
    store
    check "but by Save" "$(saved '.stripLayouts | map([.name, .widths])')" '[["Two",[30,70]],["One",[34,33,33]]]'
    wider 34; look "{\"stripLayouts\": [$two]}"
    at 659 56; type -k F2; sleep 0.8; type -M ctrl a -m ctrl; type Other -k Return; sleep 1.2
    check "without it another one is chosen" "$(saved '[.stripLayouts[].name]')" '["Other"]'
    local many
    many=$(jq -nc '[range(40) | {name: "Many \(.)", widths: [50, 50]}]')
    look "{\"stripLayouts\": [$one]}"
    type -k Home; wider; look "{\"stripLayouts\": $many}"
    type -M ctrl w -m ctrl; sleep 0.8; type -k Return; sleep 1.2
    grim /mgem/.project/tools/check/tmp-layout-no-room.png
    check "with no room for it nothing is lost and the window stays" \
        "$(saved '.stripLayouts | length') $(titles)" "40 Layouts"
    look "{\"stripLayouts\": [$two]}"; store
    check "and it can be saved once there is" "$(saved '[.stripLayouts[].name]')" '["Two","One"]'
}

save() {
    look '{}'
    act 'focus({ workspace = 2 })'
    open a b c
    lua 'mgem.share()'
    to a; act 'window.resize({ x = 127, y = 0, relative = true })'
    check "by hand the second is cut at the edge" "$(row 2)" "a 11+750, b 773+623, c 1408+623"
    point 140 14; click; type -M shift -k l -m shift -k Return; sleep 0.3; type -k s -k Return; sleep 1.2
    check "the menu asks for a name" "$(titles)" "Save this layout"
    grim /mgem/.project/tools/check/tmp-layout-save.png
    type -M ctrl a -m ctrl; type Mine -k Return; sleep 1.5
    check "what is seen is saved and used" "$(saved '[.stripLayouts, .stripUses]')" \
        '[[{"name":"Mine","widths":[60,40]}],[{"name":"2","layout":"Mine"}]]'
    check "and so the windows have it" "$(widths 2)" "750 496 750"
    window
    at 137 543 1.5
    check "the window does the same" \
        "$(saved '.stripLayouts[1]') $(mgem layout)" '{"name":"Layout 1","widths":[60,40]} Layout 1'
    type -k Escape; sleep 0.5
    to a; mgem-layout >> /tmp/layout.log 2>&1 & sleep 2.5
    check "in the strip the window has a place too" "$(row 2 | sed -E 's/ [-0-9]+[+][0-9]+//g')" "a, Layouts, b, c"
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.title == "Layouts") | .at | join(" ")')
    # The list stands above the rest there.
    at 137 181 1.5
    check "which is left out of what is seen" "$(saved '.stripLayouts[2].widths')" "[60,40]"
    type -k Escape; sleep 0.5
    act 'focus({ workspace = 4 })'
    window
    at 137 543 1
    check "nothing comes of a workspace without a strip" "$(saved '.stripLayouts | length')" 3
}

view() {
    begin
    open a b c
    point 140 14; click; type -M shift -k l -m shift -k Return; sleep 0.4
    grim /mgem/.project/tools/check/tmp-layout-menu.png
    type -k c -k Return; sleep 1.2
    check "a layout is chosen in the menu" "$(mgem layout), $(widths 2)" "Code, 496 306 432"
    act 'window.resize({ x = 100, y = 0, relative = true })'
    # With the mouse: "Widths of the layout", then "Layouts".
    point 140 14; click; point 170 189; click; sleep 0.8
    check "its widths are given again" "$(widths 2)" "496 306 432"
    point 140 14; click; point 170 215; click; sleep 0.5; point 170 97; click; sleep 1.2
    check "with the mouse as well" "$(mgem layout)" Halves
    point 140 14; click; type -M shift -k l -m shift -k Return; sleep 0.3; type -k End -k Return; sleep 0.4
    type -k Up -k Up -k Up -k Return; sleep 0.8
    check "Back leads to the menu that was there" "$(mgem mode)" grid
}

none() {
    begin Code
    open a b c
    point 140 14; click; type -M shift -k l -m shift -k Return; sleep 0.3; type -k n -k Return; sleep 1.2
    check "None takes it away" "$(mgem layout), $(widths 2)" ", 623 623 623"
    point 140 14; click; type -M shift -k l -m shift -k Return; sleep 0.3; type -k e -k Return; sleep 2.5
    check "the window opens from there" "$(titles)" Layouts
    act 'focus({ workspace = 3 })'
    point 140 14; click; type -M shift -k l -m shift -k Return; sleep 0.4; type -k Escape; sleep 0.3
    check "in a grid there is nothing to choose" "$(mgem mode)" grid
}

# Notes from here on which windows get the keyboard and which workspaces come into view. It stands in the file of
# one's own, so that it holds when the settings are read again.
listen() {
    cat >> ~/.config/mgem/hyprland.lua << 'END'
local function note(kind, name)
    local file = io.open("/tmp/events", "a")
    file:write(kind, " ", name or "", "\n")
    file:close()
end
hl.on("window.active", function(window) note("window", window and window.title) end)
hl.on("workspace.active", function(workspace) note("workspace", workspace.name) end)
END
    hyprctl reload > /dev/null; sleep 1; rm -f /tmp/events
}
noted() { cat /tmp/events 2> /dev/null | paste -sd,; rm -f /tmp/events; }
# Prints the windows from the one used last to the one used first.
order() { hyprctl -j clients | jq -r 'sort_by(.focusHistoryID) | map(.title) | join(" ")'; }

quiet() {
    begin Code
    open a b c
    to a; to c; to b
    listen
    look "{$layouts, \"stripUses\": [{\"name\": \"2\", \"layout\": \"Halves\"}]}"
    check "windows get other widths" "$(widths 2)" "623 623 623"
    check "without a word to any of them" "$(noted)" ""
    check "and the order of last use stays" "$(order)" "b c a"
    act 'focus({ workspace = 1 })'; noted > /dev/null
    look "{$layouts, \"stripUses\": [{\"name\": \"2\", \"layout\": \"Code\"}]}"
    check "also those that are not in view" "$(widths 2), $(noted)" "496 306 432, "
    act 'focus({ workspace = 2 })'
    open d
    check "one that opens is before the others" "$(order)" "d b c a"
}

busy() {
    begin Code
    open a b c
    listen
    # While the launcher has the keyboard no window can have it.
    mgem launch; sleep 0.6
    act 'window.resize({ x = 100, y = 0, relative = true })'; noted > /dev/null
    type -M logo -k w -m logo; sleep 0.6
    check "the key gives the widths again with the launcher open" "$(widths 2)" "496 306 432"
    mgem mode grid; sleep 0.6; mgem mode strip; sleep 0.8
    check "and a change of mode" "$(widths 2)" "496 306 432"
    act 'focus({ workspace = 1 })'; noted > /dev/null
    kill "$(hyprctl -j clients | jq '.[] | select(.title == "a").pid')"; sleep 3
    check "one that goes elsewhere leaves the workspace in view" "$(widths 2), $(noted | grep -o workspace)" "770 476, "
    type -k Escape; sleep 0.5
    mgem-lock wait; sleep 0.5; noted > /dev/null
    kill "$(hyprctl -j clients | jq '.[] | select(.title == "b").pid')"; sleep 4
    check "nor does it when the screen is locked" "$(widths 2), $(noted | grep -o workspace)" "1258, "
}

gone() {
    look '{"stripLayouts": [{"name": "Code", "widths": [40, 60]}, {"name": "Code 2", "widths": [30, 70]}]}'
    window
    type -k End; sleep 0.4
    look '{"stripLayouts": [{"name": "Code", "widths": [40, 60]}]}'
    type -k F2; sleep 0.8
    check "when the chosen one is gone another is chosen" "$(titles)" "Layouts, Rename"
    type -k Escape; sleep 0.5
    look '{}'
    type -M ctrl n -m ctrl; sleep 0.8
    check "with none left a new one can be made" "$(saved .stripLayouts)" '[{"name":"Layout 1","widths":[50,50]}]'
}

sizes() {
    local many; many="[$(printf '5,%.0s' $(seq 18))10]"
    look "{\"fontSize\": 20, \"stripLayouts\": [{\"name\": \"Many\", \"widths\": $many}]}"
    window
    grim /mgem/.project/tools/check/tmp-layout-large.png
    check "with large letters the window is whole on the screen" "$(hyprctl -j clients | jq -c '.[]
        | select(.class == "mgem-layout") | .at[1] >= 36 and .at[1] + .size[1] <= 720
        and .at[0] + .size[0] <= 1280')" true
    type -k Escape; sleep 0.5
    look "{\"stripLayouts\": [{\"name\": \"Many\", \"widths\": $many}]}"
    window
    act 'window.resize({ x = -500, y = -500, relative = true })'
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-layout") | .at | join(" ")')
    grim /mgem/.project/tools/check/tmp-layout-small.png
    check "it is no smaller than what is in it" \
        "$(hyprctl -j clients | jq -c '.[] | select(.class == "mgem-layout") | .size')" "[826,574]"
    at 782 544 1
    check "the last workspace has its button" "$(saved .stripUses)" '[{"name":"9","layout":"Many"}]'
    drag $((x + 753)) $((y + 138)) $((x + 774)) $((y + 138)); store
    check "and no number is over a border" "$(saved '.stripLayouts[0].widths[-2:]')" "[9,6]"
    at 60 50
    # The last number is behind the edge until Tab goes to it.
    # Before it are five buttons under the list, 18 borders, the windows with five buttons and 18 numbers.
    type -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab
    for _ in $(seq 6); do type -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab; done; sleep 0.4
    grim /mgem/.project/tools/check/tmp-layout-small-end.png
    type -M ctrl a -m ctrl; type 8 -k Return; store
    check "every number can be reached" "$(saved '.stripLayouts[0].widths[-1]')" 8
    # Where the last number stands once it has been scrolled to.
    at 60 50
    at 319 394
    type -M ctrl a -m ctrl; type 7 -k Return; store
    check "and the one that Tab goes to comes into view" "$(saved '.stripLayouts[0].widths[-1]')" 7
}

keep() {
    begin Code
    open a b c
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' < "$process/cmdline" 2> /dev/null | grep -q '^quickshell.*apps/shell.qml'; then
            kill "${process#/proc/}"
        fi
    done
    sleep 1
    lua 'hl.exec_cmd("mgem-shell")' 4
    check "a new start of mgem-shell" "$(mgem layout), $(row 2)" "Code, a 11+496, b 519+306, c 837+432"
    hyprctl reload > /dev/null; sleep 1
    check "a reload" "$(widths 2)" "496 306 432"
    lua 'mgem.set("grid")' 0.8
    check "a grid has no use for it" "$(widths 2 | grep -c '496 306 432')" 0
    lua 'mgem.set("desktop")' 0.8
    lua 'mgem.set("strip")' 0.8
    check "but it waits there" "$(mgem layout), $(widths 2)" "Code, 496 306 432"
    act 'focus({ workspace = 1 })'
    look "{$layouts, \"stripUses\": [{\"name\": \"2\", \"layout\": \"Halves\"}]}"
    check "a change reaches a workspace that is not in view" \
        "$(widths 2), $(hyprctl -j activeworkspace | jq .id)" "623 623 623, 1"
    look "{\"stripLayouts\": [{\"name\": \"Halves\", \"widths\": [90, 90, 1e9]}, 5],
        \"stripUses\": [{\"name\": \"2\", \"layout\": \"None\"}, 4]}"
    check "one that is not there is none" "$(mgem layout), $(widths 2)" ", 623 623 623"
}

screens() {
    echo 'hl.monitor({ output = "SECOND", mode = "1920x1080@60", position = "1280x0", scale = 1 })' \
        >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 0.5
    hyprctl output create headless SECOND > /dev/null; sleep 1
    look "{$layouts, \"stripScreens\": [{\"name\": \"SECOND\", \"windows\": 3}],
        \"stripUses\": [{\"name\": \"2\", \"layout\": \"Code\"}]}"
    act 'focus({ workspace = 2 })'
    open a b c
    act 'workspace.move({ workspace = 2, monitor = "SECOND" })' 1
    check "on a wider screen the widths are the same parts" "$(row 2)" "a 1291+752, b 2055+466, c 2533+656"
    lua 'hl.monitor({ output = "SECOND", mode = "1920x1080@60", position = "1280x0", scale = 1, transform = 1 })' 1.2
    check "and on a turned one" "$(row 2)" "a 1291+416, b 1719+256, c 1987+362"
    hyprctl output remove SECOND > /dev/null; sleep 1.2
    check "and when it is pulled out" "$(row 2)" "a 11+496, b 519+306, c 837+432"
    # MGEM's text window asks for at least 200, and the narrowest place has 64 with its gap.
    look '{"stripLayouts": [{"name": "Narrow", "widths": [5, 95]}], "stripUses": [{"name": "4", "layout": "Narrow"}]}'
    lua 'mgem.set("strip", "4")'
    act 'focus({ workspace = 4 })'
    act 'exec_cmd("mgem-text")' 2.5
    open z
    check "a program that asks for more gets the width of its place" "$(widths 4)" "54 1194"
}

stacks() {
    begin Code
    open a b c
    stack() { type -M logo -M alt -k "$1" -m alt -m logo; sleep 0.7; }
    stack Left
    check "two in a stack are one place" "$(row 2)" "a 11+770, c 793+476"
    open d
    check "a window comes into the stack that is in use" "$(widths 2)" "770 476"
    to a
    open e
    check "others stand beside it" "$(row 2)" "a 11+496, e 519+306, d 837+432"
    to d
    stack Right
    check "one that leaves takes a place of its own" "$(widths 2)" "496 306 432 496"
    look "{$layouts, \"stripUses\": [{\"name\": \"2\", \"layout\": \"Halves\"}]}"
    check "a stack takes a new width as one" \
        "$(hyprctl -j clients | jq -c '[.[] | select(.workspace.name == "2") | .size[0]] | unique')" "[623]"
}

frame() {
    begin
    open a b c
    local closed a b before odd
    closed=$(hyprctl -j activewindow | jq -r .address)
    act 'window.close()' 0.8
    b=$(hyprctl -j activewindow | jq -r .address)
    a=$(hyprctl -j clients | jq -r '.[] | select(.title == "a") | .address')
    before=$(row 2)
    # Hyprland goes on with the windows as they were, whatever it is asked for.
    for odd in "" "1, 2, 3" "{ width = 'wide', { '$b' } }" "{ width = 0/0, { '$b' } }" "{ width = 1/0, { '$b' } }" \
        "{ width = -1, { '$b' } }" "{ width = 0.5, { '$closed' } }"; do
        hyprctl eval "hl.plugin.mgem_frame.arrange_strip({ { { '$a' } }, $odd }, '$b')" > /dev/null
    done
    sleep 0.8
    check "what does not fit is passed over" "$(row 2)" "$before"
    check "the session says that widths can be set" \
        "$(jq .widths "${XDG_STATE_HOME:-$HOME/.local/state}/mgem/modes.json")" true
    env -u WAYLAND_DISPLAY Hyprland --verify-config --config /usr/share/mgem/hypr/mgem.lua > /tmp/verify.log 2>&1
    check "nor does a check of the configuration take that back" \
        "$(jq .widths "${XDG_STATE_HOME:-$HOME/.local/state}/mgem/modes.json")" true
    # As with a mgem-frame that is older than this: the next change of a mode writes it down. Saving a setting
    # loads Hyprland's configuration anew, which brings the function back, so it is taken away before each.
    lacking() { sleep 1; lua 'hl.plugin.mgem_frame.arrange_strip = nil'; lua "mgem.set('$1', '8')"; }
    lacking grid
    check "without it the command says so" "$(mgem layout Code 2>&1)" \
        "mgem: mgem-frame is missing or older than MGEM, so windows do not get the widths of a layout."
    check "the workspace has the layout all the same" "$(mgem layout)" Code
    lacking desktop
    check "and none is no cause to say it" "$(mgem layout --none 2>&1)" ""
    lacking grid
    window
    grim /mgem/.project/tools/check/tmp-layout-lacking.png
}

case "${1:-}" in
    use | more | fewer | hand | edit | keyboard | unsaved | button | closed | elsewhere | key | delete | save | view | \
        none | gone | sizes | quiet | busy | keep | screens | stacks | frame) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
touch /tmp/layout.log
# Quickshell can hear of the window before it knows the workspaces.
check "mgem-layout has nothing to complain of" \
    "$(grep -E 'WARN|ERROR' /tmp/layout.log | grep -vE 'locale|textinput|portal|previously tracked')" ""
check "nor has Hyprland" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
