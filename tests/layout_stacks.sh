#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that a place of a layout can be a stack, whose programs come together in their order whoever is first, and
# that nobody who types meanwhile is disturbed. Runs inside a session on a screen of 1280 x 720 at scale 1, started by
# "dev session". The parts:
#   layout_stacks.sh order     three in a stack and one at each side, while one types on another workspace
#   layout_stacks.sh typed     while one types in the one in front, which is not the chosen one
#   layout_stacks.sh held      a key that is held in the one in front goes on
#   layout_stacks.sh plain     the same as order and typed with an mgem-frame that is older
#   layout_stacks.sh rows      in the lower part of a place, and with an mgem-frame that puts none above each other
#   layout_stacks.sh windows   programs that open several windows, a login, and one that is slow with its second
#   layout_stacks.sh asks      programs that ask for the keyboard, or the whole screen, as they open
#   layout_stacks.sh whole     the one in front fills the screen, alone and with others, also on another workspace
#   layout_stacks.sh twice     the layout is used twice at once, here and on two workspaces
#   layout_stacks.sh single    a program from before opens windows for two places in the stack
#   layout_stacks.sh front     who has the keyboard while the chosen one is awaited, and when it never comes
#   layout_stacks.sh moved     the stack is moved, floated, hidden or sent away meanwhile
#   layout_stacks.sh gone      it is sent away or hidden, in each mode, and nobody is taken along
#   layout_stacks.sh direct    the function of mgem-frame, with the keyboard in the window that goes behind
#   layout_stacks.sh another   another layout with a stack there, or the same one again, before all have come
#   layout_stacks.sh apart     it is taken apart, or one is taken out of it
#   layout_stacks.sh empty     a stack without programs, with one, and with those that are not installed
#   layout_stacks.sh refused   a rule keeps one of them out of stacks
#   layout_stacks.sh kept      with "Stacks stay", and after a reload
#   layout_stacks.sh modes     another mode meanwhile, and where the windows beside the stack are then
#   layout_stacks.sh there     with windows on the workspace nothing is stacked
#   layout_stacks.sh save      "Save this layout..." with a stack, with its programs and without
#   layout_stacks.sh window    the Layouts window by keys
#   layout_stacks.sh lists     a list that is open while the layout changes, and paging in it
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

. "$(dirname "${BASH_SOURCE[0]}")/layout_session.sh"
picture() { grim "/mgem/.project/tools/check/tmp-layout-stacks-$1.png"; }
stands() { hyprctl repl "return dofile('/mgem/tests/stands.lua')('${1:-2}')"; }
shut() { local one; for one; do act "window.close({ window = 'title:^$one\$' })" 0.1; done; sleep 0.3; }
# What stands on a workspace, in the order of the alphabet, for where it does not matter who stands first.
each() { stands "${1:-2}" | tr '|' '\n' | sed 's/^ *//;s/ *$//' | sort | paste -sd,; }
on() { act "focus({ window = 'title:^$1\$' })"; }

# Saves the layout "Work", whose widths are 40, 25 and 35, with what else it has as JSON, and goes to workspace 2.
saves() { # the rest of the layout, and perhaps other settings
    echo '{"stripLayouts": [{"name": "Work", "widths": [40, 25, 35], '"$1"'}]'"${2:-}"'}' > "$settings"
    sleep 1.5
    go 2
}
# The same with left, one, two, three and right, where the second place has three with two in front.
three() {
    program left "${LEFT:-wait 0.3}" "window Left"
    program one "${ONE:-wait 2.4}" "window One"
    program two "${TWO:-wait 1.5}" "window Two"
    program three "${THREE:-wait 0.7}" "window Three"
    program right "${RIGHT:-wait 3.2}" "window Right"
    saves '"programs": ["left", "two", "right"],
        "stacks": [{"place": 2, "row": 1, "before": ["one"], "after": ["three"]}]' "${1:-}"
}
all="Left | One Two* Three | Right"

# Types for some seconds, and `typed` checks that the window with this title got every letter.
letters=$(printf 'abcdefghijklmnopqrstuvwxyz%.0s' $(seq 16))
types() { : > /tmp/typed; wtype -d 10 "$letters" & typing=$!; }
typed() {
    wait "$typing"; sleep 0.5
    check "every letter came to $1" "$(cut -d' ' -f1 /tmp/typed | uniq -c | xargs)" "${#letters} $1"
    check "in their order" "$(cut -d' ' -f2 /tmp/typed | tr -d '\n' | cksum)" "$(printf %s "$letters" | cksum)"
}
# Without the function that stacks a window behind another, as in an mgem-frame from before.
older() {
    echo 'if hl.plugin.mgem_frame then hl.plugin.mgem_frame.stack_behind = nil end' >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 1
    check "the function is not there" "$(hyprctl repl 'return tostring(hl.plugin.mgem_frame.stack_behind)')" nil
}

order() {
    three
    go 3; mgem mode strip; own Mine; await Mine
    go 2; mgem layout Work; go 3; on Mine; watch; types
    await Right; typed Mine
    check "they come together in their order, with the chosen one in front" "$(stands)" "$all"
    check "the widths are those of the places" "$(row 2 | sed 's/, /\n/g' | sort | xargs)" \
        "Left 496 One 306 Right 432 Three 306 Two 306"
    check "the person stays" "$(place) $(used), $(had)" "3 Mine, "
    go 2; check "the chosen one is in front there" "$(stands)" "$all"
    picture order
}

typed_in() {
    # Three is there first and typed in, so that two does not come forward.
    THREE="wait 0" TWO="wait 3.5" ONE="wait 4" three
    mgem layout Work; await Three; on Three; watch; types
    await One; typed Three
    check "the one that is typed in stays in front" "$(stands)" "Left | One Two Three* | Right"
}

held() {
    TWO="wait 0" ONE="wait 3.5" THREE="wait 4" three
    mgem layout Work; await Two; on Two; await Right; : > /tmp/typed
    wtype -P x -s 4500 -p x; sleep 0.3
    check "the others have come" "$(stands)" "$all"
    check "and the key was repeated all the time" "$(($(wc -l < /tmp/typed) > 80))" 1
}

plain() {
    older; order
    shut Left One Two Three Right
    typed_in
}

rows() {
    program top "wait 0.5" "window Top"
    program one "wait 1.5" "window One"
    program two "wait 1" "window Two"
    saves '"programs": ["", "top", ""], "below": [[], [{"height": 40, "program": "two"}]],
        "stacks": [{"place": 2, "row": 2, "before": ["one"]}]'
    mgem layout Work; await One
    check "under another window" "$(stands)" "Top | One Two*"
    high() { hyprctl -j clients | jq -r --arg title "$1" '.[] | select(.title == $title) | .size[1]'; }
    check "with the height of its place" "$(high Top), $(high Two)" "368, 234"
    shut Top One Two
    echo 'dofile("/mgem/tests/older_frame.lua")' >> ~/.config/mgem/hyprland.lua; hyprctl reload > /dev/null; sleep 1
    mgem layout Work; await One
    check "together also where none stands above another" "$(stands)" "Top | One Two*"
}

windows() {
    program one "wait 1.2" "dialog Login" "wait 0.8" "window One" "close Login"
    program two "wait 0.5" "window Two" "window Two-b" "wait 1" "window Two-c" "wait 8" "window Two-late"
    program three "wait 0" "window Three" "window Three-b"
    saves '"programs": ["", "two", ""], "stacks": [{"place": 2, "row": 1, "before": ["one"], "after": ["three"]}]'
    go 3; mgem mode strip; own Mine; await Mine
    go 2; mgem layout Work; go 3; types
    await Login 0.1
    check "a login is no part of it" "$(small)" "Login on 2"
    await One; typed Mine
    check "what a program opens more comes right after its first, which stays in front" \
        "$(stands)" "One Two* Two-b Two-c Three Three-b"
    await Two-late
    check "what comes much later opens like any window" "$(stands 3)" "Mine | Two-late"
}

asks() {
    program one "wait 2" "window One" "focus One" "wait 0.5" "focus One"
    program two "wait 0.3" "window Two"
    program three "wait 2.5" "window Three" "fill Three"
    saves '"programs": ["", "two", ""], "stacks": [{"place": 2, "row": 1, "before": ["one"], "after": ["three"]}]'
    mgem layout Work; await Two; on Two; watch; types
    await Three 1.5; typed Two
    check "one that asks for the keyboard does not get it" "$(used) $(stands), $(had)" "Two One Two* Three, "
    check "nor the screen" "$(hyprctl -j activewindow | jq -c '[.title, .fullscreen]')" '["Two",0]'
}

whole() {
    TWO="wait 0" LEFT="wait 0" THREE="wait 3" ONE="wait 4" three
    filled() { hyprctl -j activewindow | jq -c '[.title, .fullscreen, .size]'; }
    mgem layout Work; await Two; on Two; lua 'mgem.fullscreen.whole()' 0.5; types
    await One; typed Two
    check "one that fills the screen before it is a stack keeps it" "$(filled)" '["Two",2,[1280,720]]'
    lua 'mgem.fullscreen.whole()' 0.8
    check "and stands with the others after it" "$(stands)" "$all"
    shut Left One Two Three Right
    TWO="wait 4" LEFT="wait 0" THREE="wait 0" ONE="wait 0.5" three
    mgem layout Work; await One; on Three; lua 'mgem.fullscreen.whole()' 0.5
    go 3; own Mine; await Mine; await Right; await Two
    go 2 0.8
    check "the chosen one does not take the screen from another" "$(filled), $(stands | grep -o 'One.*')" \
        '["Three",2,[1280,720]], One Two Three* | Right'
}

twice() {
    three
    mgem layout Work; mgem layout Work; await Right
    check "used twice at once it starts once" "$(titles), $(stands)" "Left One Right Three Two, $all"
    shut Left One Two Three Right
    mgem layout Work; go 4; mgem layout Work; sleep 0.3
    for _ in $(seq 60); do [ "$(titles | wc -w)" = 10 ] && break; sleep 0.1; done; sleep 0.8
    check "on two workspaces at once each has its own" "$(stands 2), $(stands 4)" "$all, $all"
}

single() {
    program one --single "wait 0.5" "window Shared"
    program two "wait 1.5" "window Two"
    saves '"programs": ["two", "", ""], "stacks": [{"place": 1, "row": 1, "before": ["one"], "after": ["one"]}]'
    go 4; mgem mode strip
    opens "window Before" "--single one"; await Before
    go 2; mgem layout Work; await Two
    check "one process fills both of its places" "$(stands), $(stands 4)" "Before Two* Before, Before"
}

front() {
    TWO="wait 3" ONE="wait 0.5" THREE="wait 1" LEFT="wait 60" RIGHT="wait 60" three
    watch; mgem layout Work; await Three
    check "none gets the keyboard before the chosen one" "$(stands), $(had)" "One* Three, "
    await Two
    check "which then has it and is in front" "$(stands), $(used), $(had)" "One Two* Three, Two, Two"
    shut One Two Three
    TWO="wait 60" ONE="wait 1" THREE="wait 0.5" LEFT="wait 60" RIGHT="wait 60" three
    mgem layout Work; await One; expire; sleep 0.5
    check "where it does not come the first one stays in front" "$(stands)" "One Three*"
    point 640 400; click
    check "and can be used" "$(used)" Three
}

moved() {
    TWO="wait 0" THREE="wait 0.5" ONE="wait 5" RIGHT="wait 0" three
    again() {
        shut Left One Two Three Right Mine
        go 2; mgem layout Work; await Three; await Right; on Two
    }
    again; lua 'mgem.move("right")'; await One
    check "the late one comes to where the stack is moved" "$(stands)" "Left | Right | One Two* Three"
    again; lua 'mgem.float()'; await One
    check "floats with it" "$(stands | tr '|' '\n' | grep '~' | xargs)" "One Two* Three~"
    again; act "window.move({ workspace = 4, follow = false })"; await One
    check "goes to another workspace" "$(place), $(stands), $(stands 4)" "2, Left | Right, One Two* Three~"
    again; lua 'mgem.hiding.hide()'; await One
    check "and is hidden" "$(stands), $(stands special:mgem-hidden)" "Left | Right, One Two* Three"
    lua 'mgem.hiding.bring_back_all()' 1
    check "until the stack comes back" "$(stands)" "Left | Right | One Two* Three"
}

gone() {
    program one "wait 1" "window One"
    program two "wait 4" "window Two"
    saves '"programs": ["one", "", ""], "stacks": [{"place": 1, "row": 1, "after": ["two"]}]'
    local mode way where
    watch
    for mode in strip grid desktop; do
        for way in send hide; do
            # Another mode, and back, as the first window then does not count as that of the layout.
            mgem layout Work; sleep 0.3; mgem mode grid; mgem mode "$mode"; await One
            if [ "$way" = send ]; then where=4; act "window.move({ workspace = 4, follow = false })"
            else where=special:mgem-hidden; lua 'mgem.hiding.hide()'; fi
            : > /tmp/had; await Two
            check "$mode, $way: the late one joins the stack, and nobody is taken there" \
                "$(place), $(used), $(had), $(stands $where | tr -d '~')" "2, , , One* Two"
            shut One Two; mgem mode strip
        done
    done
    program one "wait 4" "window One"; program two "wait 1" "window Two"; sleep 1
    mgem layout Work; sleep 0.3; mgem mode grid; await Two; act "window.move({ workspace = 4, follow = false })"
    : > /tmp/had; await One
    check "so does the chosen one" "$(place), $(used), $(had), $(stands 4 | tr -d '~')" "2, , , One* Two"
    shut One Two; program one "wait 1" "window One"; program two "wait 4.5" "window Two"; sleep 1
    mgem layout Work; sleep 0.3; mgem mode grid; await One
    act "window.move({ workspace = 4, follow = false })"; own Mine; await Mine; : > /tmp/typed
    wtype -P x -s 4500 -p x; sleep 0.3
    check "a key that is held in another window goes on" \
        "$(cut -d' ' -f1 /tmp/typed | sort -u) $(($(wc -l < /tmp/typed) > 80)), $(stands 4 | tr -d '~')" \
        "Mine 1, One* Two"
}

direct() {
    behind() {
        hyprctl repl "local one, other = hl.get_window('title:^B\$'), hl.get_window('title:^A\$')
            return tostring(hl.plugin.mgem_frame.stack_behind(one.address, other.address, 2))"
        sleep 0.5; : > /tmp/typed; type abc
    }
    letters() { echo "$(place) $(used) $(cut -d' ' -f1 /tmp/typed | uniq -c | xargs)"; }
    echo '{}' > "$settings"; sleep 1.5; go 2; mgem mode strip
    own A; await A; lua 'mgem.stacks.toggle()'
    go 3; mgem mode strip; own B; await B; on B
    check "on another workspace it is refused" "$(behind)" false
    check "and the keyboard stays where the letters go" "$(letters)" "3 B 3 B"
    act "window.close()"; go 2
    hyprctl eval 'hl.config({ group = { auto_group = false } })' > /dev/null
    own B; await B; on B
    check "beside it, it is done" "$(behind), $(stands)" "true, A* B"
    check "and the one in front has the keyboard and the letters" "$(letters)" "2 A 3 A"
}

another() {
    program a "wait 2.5" "window A"; program b "wait 3" "window B"
    program c "wait 1" "window C"; program d "wait 1.5" "window D"
    program e "wait 0.3" "window E"; program f "wait 5" "window F"
    echo '{"stripLayouts": [{"name": "Work", "widths": [40, 60], "programs": ["a", ""],
            "stacks": [{"place": 1, "row": 1, "after": ["b"]}]},
        {"name": "Other", "widths": [30, 70], "programs": ["c", ""],
            "stacks": [{"place": 1, "row": 1, "after": ["d"]}]},
        {"name": "Again", "widths": [100], "programs": ["e"],
            "stacks": [{"place": 1, "row": 1, "after": ["f"]}]}]}' > "$settings"
    sleep 1.5; go 2; watch
    mgem layout Work; sleep 0.3; mgem layout Other; await B
    check "each layout has its own stack" "$(each), $(used), $(had)" "A* B,C* D, C, C"
    shut A B C D
    mgem layout Again; await E; act "window.move({ workspace = 4, follow = false })"
    mgem layout Again; await F 4
    check "the same one again has another, and the first gets its late one where it is" \
        "$(stands | tr -d '~'), $(stands 4 | tr -d '~')" "E* F, E* F"
}

apart() {
    program one "wait 4" "window One"
    program two "wait 0" "window Two"
    program three "wait 0.5" "window Three"
    program four "wait 4.6" "window Four"
    saves '"programs": ["", "two", ""],
        "stacks": [{"place": 2, "row": 1, "before": ["one"], "after": ["three", "four"]}]'
    mgem layout Work; await Three; on Two; lua 'mgem.stacks.toggle()'; types
    await Four; typed Two
    check "once it is taken apart the late ones are windows like any other" \
        "$(each)" "Four,One,Three,Two"
    shut One Two Three Four
    mgem layout Work; await Three; on Two; lua 'mgem.stacks.move("down")'; await Four
    check "with one taken out they come to those that are left" \
        "$(each | tr -d '*')" "One Three Four,Two"
}

empty() {
    program left "window Left"
    saves '"programs": ["left", "", ""], "stacks": [{"place": 2, "row": 1}]'
    mgem layout Work; await Left; own A; await A
    check "the first window begins the stack" "$(stands)" "Left | A*"
    own B; await B
    check "and the next one comes to it" "$(stands), $(used)" "Left | A B*, B"
    saves '"stacks": [{"place": 1, "row": 1}]'; go 4; mgem mode strip; sleep 0.5
    mgem layout Work; own C; await C; own D; await D
    check "also where the layout has no programs at all" "$(stands 4)" "C D*"
    act "window.close()"; act "window.close()"; own E; await E
    check "but not again when it has gone" "$(stands 4)" "E"
    saves '"programs": ["left", "", ""], "stacks": [{"place": 1, "row": 1}]'; go 5
    mgem layout Work; await Left; own F; await F
    check "one program alone is a stack too" "$(stands 5)" "Left F*"
    program other "wait 0.5" "window Other"
    saves '"programs": ["gone", "", ""], "stacks": [{"place": 1, "row": 1, "before": ["left"], "after": ["other"]}]'
    go 6; watch; mgem layout Work; await Other
    check "without the chosen one the first has the keyboard" "$(stands 6), $(had)" "Left* Other, Left"
    sleep 2
    check "a notice says what is not there" "$(grep -rhoc "gone is not installed\." ~/.local/state/mgem/notices.json)" 1
}

refused() {
    program one "wait 0" "window One"
    program two "wait 0.7" "window Two"
    program three "wait 1.4" "window Three"
    echo 'hl.window_rule({ name = "no", match = { class = "^(one)$" }, group = "deny" })' \
        >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 1
    saves '"programs": ["two", "", ""], "stacks": [{"place": 1, "row": 1, "before": ["one"], "after": ["three"]}]'
    mgem layout Work; await Three
    check "the others come together without the first" "$(each)" "One,Two* Three"
    shut One Two Three
    sed -i 's/(one)/(three)/' ~/.config/mgem/hyprland.lua; hyprctl reload > /dev/null; sleep 1
    mgem layout Work; await Three
    check "and without the last" "$(each)" "One Two*,Three"
}

kept() {
    ONE="wait 4" three ', "stacksStay": true'
    mgem mode strip; own Mine; await Mine; lua 'mgem.stacks.toggle()'; act "window.close()" 0.8
    mgem layout Work; await Two; hyprctl reload config-only > /dev/null; await One
    check "the layout counts, and outlasts a reload" "$(stands)" "$all"
    shut One Three
    check "a stack stays one then" "$(stands)" "Left | Two* | Right"
}

modes() {
    for first in Left Right; do
        # Whichever of the two has opened first.
        if [ "$first" = Left ]; then LEFT="wait 0" RIGHT="wait 0.6"; else LEFT="wait 0.6" RIGHT="wait 0"; fi
        LEFT=$LEFT RIGHT=$RIGHT TWO="wait 1.2" THREE="wait 1.8" ONE="wait 5" three
        mgem layout Work; await Three
        check "$first was first: in the strip" "$(stands)" "Left | Two* Three | Right"
        mgem mode grid; await One
        check "$first was first: the stack is whole in a grid" "$(each)" \
            "Left,One Two* Three,Right"
        echo "    in the grid: $(stands)"
        shut Left One Two Three Right
        mgem mode strip
    done
}

there() {
    three; mgem mode strip
    own A; await A; own B; await B
    mgem layout Work; sleep 1.5
    check "they get the widths, and nothing starts or is stacked" "$(stands), $(row 2)" "A | B, A 770, B 476"
}

save() {
    program apple "window Apple"
    program banana "window Banana"
    program cherry "window Cherry"
    echo '{}' > "$settings"; sleep 1.5; go 2; mgem mode strip
    opens "window Apple" apple; await Apple
    opens "window Banana" banana; await Banana; lua 'mgem.stacks.toggle()'
    opens "window Odd" odd; await Odd
    opens "window Cherry" cherry; await Cherry; lua 'mgem.stacks.turn(false)'; lua 'mgem.stacks.turn(false)'
    check "a stack to be saved" "$(stands)" "Apple | Banana* Odd Cherry"
    asked() { point 140 14; click; type -M shift -k l -m shift -k Return; sleep 0.3; type -k s -k Return; sleep 1.2; }
    asked; picture save
    type -M ctrl a -m ctrl; type Bare; type -k Return; sleep 1.5
    saved() { jq -c --arg name "$1" '.stripLayouts[] | select(.name == $name) | del(.name)' "$settings"; }
    check "without programs it is a stack" "$(saved Bare)" '{"widths":[50,50],"stacks":[{"place":2,"row":1}]}'
    asked; type -M ctrl a -m ctrl; type Full; type -k Tab -k Tab -k space; sleep 1.5
    check "with them it has those that are known, in their order" "$(saved Full)" \
        '{"widths":[50,50],"programs":["apple","banana"],"stacks":[{"place":2,"row":1,"after":["cherry"]}]}'
}

window() {
    program apple "window Apple"
    program banana "window Banana"
    program cherry "window Cherry"
    saves '"programs": ["apple", "", ""]'
    mgem-layout > /tmp/layout.log 2>&1 &
    await Layouts 1.5
    saved() {
        sleep 0.5; type -M ctrl s -m ctrl; sleep 0.8
        jq -c '.stripLayouts[0] | [.programs, .stacks]' "$settings"
    }
    # From the list past the five buttons and the two borders to the windows.
    type -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab -k Tab
    type -M ctrl t -m ctrl
    check "Ctrl+T makes a stack" "$(saved)" '[["apple","",""],[{"place":1,"row":1}]]'
    type -k Return; sleep 0.8; type -M ctrl n -m ctrl; sleep 0.8
    type "bana"; type -k Return; type "cher"; type -k Return; sleep 0.3; picture add
    type -k Escape; sleep 0.5
    type -M ctrl -k Up -m ctrl; type -k space; sleep 0.3; picture programs
    check "nothing is changed before OK" "$(jq -c '.stripLayouts[0].stacks' "$settings")" '[{"place":1,"row":1}]'
    type -k Return; sleep 0.5; picture stack
    check "programs are added, moved and brought to the front" "$(saved)" \
        '[["cherry","",""],[{"place":1,"row":1,"before":["apple"],"after":["banana"]}]]'
    type -M alt l -m alt
    check "Alt+L brings the next one to the front" "$(saved)" \
        '[["banana","",""],[{"place":1,"row":1,"before":["apple","cherry"]}]]'
    type -k Return; sleep 0.8; type -k Home -k Delete -k Escape; sleep 0.5
    check "Escape leaves it as it was" "$(saved)" '[["banana","",""],[{"place":1,"row":1,"before":["apple","cherry"]}]]'
    type -M ctrl t -m ctrl; sleep 0.5; picture unstacked
    check "Ctrl+T keeps the one in front" "$(saved)" '[["banana","",""],[]]'
    check "the window has nothing to complain of" "$(grep -i "warn\|error" /tmp/layout.log | grep -cv "qpa\|portal")" 0
}

lists() {
    program apple "window Apple"; program banana "window Banana"; program cherry "window Cherry"
    saves '"programs": ["cherry", "banana", ""], "below": [[{"height": 50, "program": "apple"}], [], []],
        "stacks": [{"place": 1, "row": 2, "after": ["banana", "cherry", "banana", "cherry", "banana", "cherry",
        "banana", "cherry", "banana", "cherry", "banana", "cherry"]}]'
    # The keyboard of "type" has its keys in other places than a real one.
    echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 0.5
    mgem-layout > /tmp/layout.log 2>&1 &
    await Layouts 1.5
    asked() { hyprctl -j clients | jq -r '[.[] | select(.class == "mgem-layout") | .title] | sort | join(", ")'; }
    # From the list past the five buttons and the three borders to the windows.
    for _ in $(seq 9); do type -k Tab; done; type -k Down
    type -k Return; sleep 0.8
    check "the programs of a stack are asked for" "$(asked)" "Layouts, Stack in window 1b"
    # As in pagekeys.sh: the keyboard has to have the key that Hyprland sends.
    wtype -s 200 -p Next -p Prior -P Super_L -M logo -s 60 -k v -s 60 -m logo -p Super_L -s 300; picture paged
    type -k Delete -k Return; sleep 0.5; type -M ctrl s -m ctrl; sleep 0.8
    check "Super+V goes a page down in them" \
        "$(jq -c '.stripLayouts[0].stacks[0].after | length, .[4:8]' "$settings" | xargs)" \
        "11 [banana,cherry,cherry,banana]"
    type -k Return; sleep 0.8; on Layouts; type -M ctrl j -m ctrl; sleep 0.5
    check "the list goes when its window is another one" "$(asked)" Layouts
    type -M ctrl s -m ctrl; sleep 0.8
    check "and nothing is put in a wrong place" \
        "$(jq -c '.stripLayouts[0].programs' "$settings")" '["apple","banana",""]'
    type -M ctrl t -m ctrl; sleep 0.3; type -M ctrl s -m ctrl; sleep 0.8; type -k Return; sleep 0.8
    check "one program is asked for" "$(asked)" "Layouts, Program for window 1"
    jq -c '.stripLayouts[0].programs = ["banana", "cherry", "apple"]' "$settings" > /tmp/new; cp /tmp/new "$settings"
    sleep 1.5
    check "that goes too, also when another program changes the layout" "$(asked)" Layouts
}

case "${1:-}" in
    typed) typed_in ;;
    order | held | plain | rows | windows | asks | whole | twice | single | front | moved | gone | direct | another | \
        apart | empty | refused | kept | modes | there | save | window | lists) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
