#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the stacks of windows and their keys in a real MGEM session. Runs inside a session on a
# screen of 1280 x 720 at scale 1, started by "dev session", which gives it "type". The parts do not
# depend on each other and can run in sessions side by side:
#   stacks.sh strip      making, joining, leaving and taking apart in a strip
#   stacks.sh row        a stack among others in a strip: its width, new windows, the other keys
#   stacks.sh grid       the same in a grid
#   stacks.sh desktop    the same on a desktop
#   stacks.sh keys       the keys within a stack, and those that are the program's outside one
#   stacks.sh modes      a stack when the mode changes, and when it goes to another workspace
#   stacks.sh closing    windows that close and open
#   stacks.sh earlier strip|desktop
#                        windows that close by themselves in front of the one in use, on a desktop
#                        with programs of X11
#   stacks.sh order      where a window that leaves comes to stand in a strip
#   stacks.sh refused    windows that Hyprland keeps out of stacks
#   stacks.sh stay strip|grid|desktop|unseen|damaged|screens
#                        with "Stacks stay", a stack whose windows go, and the place that is remembered
#   stacks.sh ways       the same when windows are hidden, moved, floated or fill the screen, with two stacks, and
#                        when the mode changes
#   stacks.sh letgo      how a remembered stack is seen, and ends: Super+S, the setting, and what a reload leaves
#   stacks.sh screens    a stack on a desktop when its screen goes or gets another scale
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.4}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.4}"; }
open() { for title in "$@"; do act "exec_cmd('kitty --title $title')" 0.8; done; }
to() { act "focus({ window = 'title:^$1\$' })" 0.2; }
look() { echo "$1" > ~/.config/mgem/settings.json; sleep 1.3; }
# Presses a key with Super, or with Super and Alt.
super() { type -M logo -k "$1" -m logo; sleep 0.4; }
stack() { type -M logo -M alt -k "$1" -m alt -m logo; sleep 0.4; }
used() { hyprctl -j activewindow | jq -r .title; }
# Prints the windows of a workspace by their places, those of a stack together: "a b+C", with the one in
# front of a stack as a capital.
row() {
    hyprctl -j clients | jq -r --arg name "$1" '
        (map({ key: .address, value: . }) | from_entries) as $all
        | [.[] | select(.workspace.name == $name and (.grouped == [] or .grouped[0] == .address))]
        | sort_by(.at) | map(if .grouped == [] then .title
            else [.grouped[] | $all[.] | if .visible then .title | ascii_upcase else .title end] | join("+") end)
        | join(" ")'
}
# Prints where the windows of a workspace are, each place once.
places() {
    hyprctl -j clients | jq -r --arg name "$1" \
        '[.[] | select(.workspace.name == $name) | "\(.at[0]),\(.at[1])+\(.size[0])x\(.size[1])"] | unique | join(" ")'
}
widths() { places "$1" | grep -o '+[0-9]*' | tr -d + | sort -n | paste -sd' '; }

strip() {
    look '{"stripWindows": 3}'
    act 'focus({ workspace = 2 })'
    open a b c
    check "three windows have a third each" "$(row 2), $(widths 2)" "a b c, 411 411 412"
    stack Left
    check "a window comes into a stack with its neighbour" "$(row 2), $(used)" "a b+C, c"
    check "which counts as one, so two share the screen" "$(widths 2)" "623 623"
    stack Left
    check "in the stack it changes places" "$(row 2), $(used)" "a C+b, c"
    stack h
    check "past the end it stands on that side" "$(row 2), $(used)" "a c b, c"
    check "and all have a third again" "$(widths 2)" "411 411 412"
    stack Right
    check "from the left it comes in after the one in front too" "$(row 2)" "a b+C"
    stack h; stack l; stack l
    check "and leaves on the right" "$(row 2), $(used)" "a b c, c"
    stack Up
    check "there is nothing above in a strip" "$(row 2)" "a b c"
    stack Right
    check "nor to the right of the last" "$(row 2)" "a b c"
    stack Left; stack Left; stack Left; stack Left
    check "it goes on to the next stack" "$(row 2)" "a+C b"
}

row_of_stacks() {
    look '{"stripWindows": 3}'
    act 'focus({ workspace = 2 })'
    open a c b
    to c; stack Left
    to b; stack Left
    check "a third window comes to a stack" "$(row 2), $(widths 2)" "a+c+B, 1258"
    super s
    check "Super+S takes it apart in its order" "$(row 2), $(used), $(widths 2)" "a c b, b, 411 411 412"
    stack Left
    open d
    check "a new window comes to the stack in use" "$(row 2), $(used)" "a c+b+D, d"
    act 'window.resize({ x = 100, y = 0, relative = true })'
    super w
    check "Super+W counts the stack as one" "$(widths 2)" "623 623"
    stack Down
    check "down leaves at once" "$(row 2), $(used)" "a c+B d, d"
    super Left; super Left
    check "Super and an arrow go from stack to stack" "$(used)" a
    super Right; super Right
    check "and back over all of it" "$(used)" d
    super Left
    type -M logo -M shift -k Left -m shift -m logo; sleep 0.4
    type -M logo -M shift -k Left -m shift -m logo; sleep 0.4
    check "with Shift the whole stack moves" "$(row 2), $(used)" "c+B a d, b"
}

grid() {
    act 'focus({ workspace = 3 })'
    # One on the left with the full height, and two on the right.
    open a; act 'layout("preselect r")'
    open b; act 'layout("preselect d")'
    open c
    check "three windows in a grid" "$(row 3), $(places 3 | wc -w)" "a b c, 3"
    stack Up
    check "a window is stacked with the one above" "$(row 3), $(used), $(places 3 | wc -w)" "a b+C, c, 2"
    stack Down
    check "down it stands below" "$(row 3), $(used)" "a b c, c"
    check "with the same width" "$(hyprctl -j clients | jq '[.[] | select(.title != "a") | .size[0]] | unique | length')" 1
    stack Left
    check "to the left it comes to the large one" "$(row 3)" "a+C b"
    stack Left; stack Left
    check "and leaves on its left" "$(row 3), $(used)" "c a b, c"
    super s
    check "a window can be a stack alone" "$(row 3)" "C a b"
    stack Right
    check "which the key to a side makes a window again" "$(row 3), $(used)" "c a b, c"
    stack Right; stack Left
    check "and then takes to its neighbour" "$(row 3)" "C+a b"
    super s
    check "Super+S takes the stack apart" "$(row 3), $(used)" "c a b, c"
    super s; super s
    check "and one that is alone is a window again" "$(row 3)" "c a b"
}

desktop() {
    # Three windows with their middles on one line, and room beside them.
    put() {
        lua "local w = hl.get_window('title:^$1\$')
            hl.dispatch(hl.dsp.window.resize({ x = 300, y = 200, window = w }))
            hl.dispatch(hl.dsp.window.move({ x = $2, y = $3, window = w }))" 0.2
    }
    of() { hyprctl -j clients | jq -c --arg title "$1" '.[] | select(.title == $title) | [.at[], .size[]]'; }
    open a b c
    put a 100 200; put b 480 220; put c 860 200
    to c; stack Left
    check "a floating window comes to the one on its left" "$(row 1), $(of c)" "a b+C, [480,220,300,200]"
    stack Right
    check "and leaves on its right, beside it" "$(row 1), $(of b) $(of c)" "a b c, [480,220,300,200] [792,220,300,200]"
    stack Left; stack Down
    check "down it stands below, frame and all" "$(of b) $(of c)" "[480,220,300,200] [480,477,300,200]"
    check "and is in use" "$(used)" c
    stack Up; put c 960 220
    check "a stack is moved as one" "$(of b) $(of c)" "[960,220,300,200] [960,220,300,200]"
    stack Right
    check "with no room beside it, it lies over the stack" "$(of b) $(of c)" "[960,220,300,200] [928,252,300,200]"
    stack Right
    to a; stack Right
    check "the three together" "$(row 1)" "b+c+A"
    super s
    check "taken apart, all titles are seen" "$(hyprctl -j clients | jq '[.[].at] | unique | length'), $(used)" "3, a"
    look '{"stripLayouts": [{"name": "Wide", "widths": [70, 30]}]}'
    to a; stack Left
    act "exec_cmd('mgem-layout')" 2
    # Whether a window floats and how many it is stacked with.
    stands() { hyprctl -j clients | jq -c --arg title "$1" '.[] | select(.title == $title) | [.floating, (.grouped | length)]'; }
    check "one of MGEM's small programs comes to the stack in use" "$(stands Layouts), $(used)" "[true,3], Layouts"
    type -k F2; sleep 0.4
    check "what it asks does not" "$(stands Rename), $(used)" "[true,0], Rename"
    stack Left; super s
    check "nor with the keys" "$(stands Rename), $(stands Layouts)" "[true,0], [true,3]"
}

keys() {
    act 'focus({ workspace = 2 })'
    # What the terminal is sent, in a file for each.
    for title in a b c; do
        act "exec_cmd([[kitty --title $title sh -c 'stty raw -echo; exec cat > /tmp/$title.typed']])" 0.8
    done
    alt() { type -M alt -k "$1" -m alt; sleep 0.4; }
    typed() { cat -v "/tmp/$1.typed"; }
    alt h; alt l
    check "outside a stack the program gets the keys" "$(typed c), $(used)" "^[h^[l, c"
    super s; alt h
    check "and in a stack of one" "$(typed c)" "^[h^[l^[h"
    super s; stack Left; to a; stack Right
    check "three in a stack" "$(row 2)" "b+c+A"
    alt l
    check "Alt+L brings the next to the front" "$(row 2), $(used)" "B+c+a, b"
    alt l; alt l
    check "and goes round" "$(row 2)" "b+c+A"
    alt h
    check "Alt+H the one before" "$(row 2), $(used)" "b+C+a, c"
    check "and no program gets them" "$(typed a)$(typed b)$(typed c)" "^[h^[l^[h"
    lua 'hl.dispatch(hl.dsp.exec_cmd("mgem launch"))' 1
    alt l
    check "with the launcher open the stack stays" "$(row 2)" "b+C+a"
    type -k Escape; sleep 0.4
    # Keys of one's own.
    echo '{ "keys": { "stack": ["SUPER + G"], "stack_next": ["ALT + N"] } }' > ~/.config/mgem/shortcuts.json; sleep 1.5
    alt n
    check "a key of one's own does it" "$(row 2)" "b+c+A"
    super g
    check "and one for the stack" "$(row 2)" "b c a"
    to a
    check "the usual one is the program's then" "$(alt l; typed a)" "^[l"
}

modes() {
    of() { hyprctl -j clients | jq -c --arg title "$1" '.[] | select(.title == $title) | [.at[], .size[]]'; }
    open a b
    to b; act 'window.move({ x = 100, y = 100 })'
    to a; act 'window.move({ x = 200, y = 110 })'
    stack Left
    check "a stack on a desktop" "$(row 1)" "b+A"
    before="$(of a)"
    lua 'mgem.set("strip")'
    check "is one in a strip" "$(row 1), $(widths 1)" "b+A, 1258"
    open c; stack Down
    lua 'mgem.set("grid")'
    check "and in a grid" "$(row 1), $(places 1 | wc -w)" "c b+A, 2"
    lua 'mgem.set("desktop")'
    check "and stands in its old place on the desktop" "$(of a) $(of b)" "$before $before"
    to b
    act 'window.move({ workspace = 2, follow = false })'
    check "it goes to a strip as one" "$(row 2), $(widths 2)" "B+a, 1258"
    act 'focus({ workspace = 2 })'
    act 'window.fullscreen({ mode = "fullscreen" })'
    super s
    check "one that fills the screen is taken apart" "$(row 2), $(widths 2)" "b a, 623 623"
    act 'window.fullscreen({ mode = "fullscreen" })'
    stack Right
    check "and stacked" "$(hyprctl -j clients | jq '[.[].fullscreen] | add'), $(row 2)" "0, a+B"
}

closing() {
    act 'focus({ workspace = 2 })'
    open a b c
    stack Left; stack Right; stack Left; to a; stack Right
    check "three in a stack" "$(row 2)" "b+c+A"
    super q
    check "one that closes leaves the others stacked" "$(row 2)" "b+C"
    kill "$(hyprctl -j clients | jq '.[] | select(.title == "b").pid')"; sleep 0.8
    check "the last is a stack no more, also when one behind closes" "$(row 2), $(used)" "c, c"
    check "and fills the strip" "$(widths 2)" 1258
    open d; stack Left
    act 'focus({ workspace = 1 })'
    kill "$(hyprctl -j clients | jq '.[] | select(.title == "d").pid')"; sleep 0.8
    check "also on a workspace that is not in view" "$(row 2), $(hyprctl -j activeworkspace | jq .id)" "c, 1"
    # Both at once.
    act 'focus({ workspace = 2 })'; open e
    stack Left
    hyprctl -j clients | jq '.[].pid' | xargs kill; sleep 1
    check "all at once" "$(hyprctl -j clients | jq length)" 0
}

earlier() {
    local at=2 kind=""
    if [ "$1" = desktop ]; then at=1 kind="-o linux_display_server=x11"; fi
    act "focus({ workspace = $at })"
    ends() { hyprctl -j clients | jq --arg titles "$1" '.[] | select(.title | inside($titles)).pid' | xargs kill; sleep 0.8; }
    act "exec_cmd('kitty $kind --title o')" 0.8
    lua "hl.config({ group = { auto_group = false } })"
    for title in p q r s; do
        act "exec_cmd('kitty $kind --title $title')" 0.8
        # The keys go by where windows stand, which is by chance on a desktop.
        lua "local w, p = hl.get_window('title:^$title\$'), hl.get_window('title:^p\$')
            if w == p then hl.dispatch(hl.dsp.group.toggle({ window = p })) else p.group:add(w) end
            hl.dispatch(hl.dsp.event('mgem-stacks'))" 0.2
    done
    to r
    ends p
    check "when the first closes, the one in use stays" "$(row $at | tr ' ' '\n' | grep +), $(used)" "q+R+s, r"
    alt() { type -M alt -k "$1" -m alt; sleep 0.4; }
    alt h
    check "and the keys go on" "$(used)" q
    to r; to o
    ends q
    check "in a stack that is not in use, too" "$(row $at | tr ' ' '\n' | grep +), $(used)" "R+s, o"
    act "exec_cmd('kitty $kind --title t')" 0.8
    lua "hl.get_window('title:^r\$').group:add(hl.get_window('title:^t\$'), 1)"
    lua "hl.get_window('title:^r\$').group:add(hl.get_window('title:^o\$'), 1)"
    to r
    check "four in a stack" "$(row $at)" "o+t+R+s"
    ends ot
    check "two that close at once" "$(row $at), $(used)" "R+s, r"
    # A dialog, say, that opens in the same moment.
    act "exec_cmd('kitty $kind --title z')" 0.8
    to r
    lua "local once = true
        hl.on('window.active', function(window)
            if once and window and window.title == 's' then
                once = false
                hl.dispatch(hl.dsp.focus({ window = 'title:^z\$' }))
            end
        end)" 0.1
    ends r
    check "and the one in use, which leaves the keyboard to what has it by then" "$(row $at | tr ' ' '\n' | grep -i s), $(used)" "s, z"
}

order() {
    look '{"stripWindows": 3}'
    act 'focus({ workspace = 2 })'
    open a b c d e
    to c; stack Left; to d; stack Left; to b
    check "a stack of three between two windows" "$(row 2)" "a B+c+d e"
    stack Left
    check "the first leaves on the left" "$(row 2), $(used)" "a b C+d e, b"
    stack Right; stack Left; stack Left
    check "also when it has been in the stack before" "$(row 2), $(used)" "a b C+d e, b"
    stack Right; stack Left
    check "back as the first" "$(row 2)" "a B+c+d e"
    stack Up
    check "up it stands beside the stack" "$(row 2), $(used)" "a C+d b e, b"
    stack Left; stack Down
    check "and down" "$(row 2), $(used)" "a c+D b e, b"
    stack Left; stack Left; stack Down
    check "from the middle too" "$(row 2), $(used)" "a c+D b e, b"
}

refused() {
    echo 'hl.window_rule({ match = { title = "^no$" }, group = "deny" })' >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 0.5
    state() { hyprctl -j clients | jq -c --arg title "$1" '.[] | select(.title == $title) | [.grouped, .fullscreen, .tags]'; }
    open a no
    lua 'mgem.set("strip")'
    act 'window.fullscreen({ mode = "maximized" })'
    before="$(state a) $(state no)"
    check "one that fills the screen has a place on the desktop" "$(grep -c '\],1,.*mgem-place' <<< "$(state no)")" 1
    stack Left
    check "kept out, it is as it was" "$(state a) $(state no)" "$before"
    act 'window.fullscreen({ mode = "maximized" })'
    to a
    before="$(state a) $(state no)"
    stack Right
    check "nobody comes to it" "$(state a) $(state no)" "$before"
    to no; act 'window.close()'; open b c; stack Left; to a
    lua 'hl.dispatch(hl.dsp.group.lock({ all = true, action = "enable" }))'
    before="$(row 1), $(state a)"
    stack Right
    check "nor does one come to a stack while all are locked" "$(row 1), $(state a)" "$before"
    check "which is one of two" "$(row 1)" "a b+C"
}

# With "Stacks stay" on, or as the settings say.
stay() { look "${1:-{\"stacksStay\": true, \"stripWindows\": 3\}}"; }
kept="$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/mgem-stacks.lua"
# Prints the workspaces that remember a stack.
remembered() {
    grep -o '\["[^"]*"\]' "$kept" 2> /dev/null | tr -d '[]"' | sort | paste -sd' '
}
place() { hyprctl -j clients | jq -c --arg title "$1" '.[] | select(.title == $title) | [.at[], .size[]]'; }
# Prints how many windows are in the stack of one, or 0 for one that is in none.
stacked() { hyprctl -j clients | jq --arg title "$1" '.[] | select(.title == $title) | .grouped | length'; }
end() { for title in "$@"; do lua "hl.dispatch(hl.dsp.window.close({ window = 'title:^$title\$' }))" 0.8; done; }
# Opens a window that floats by itself, as dialogs do.
dialog() {
    cat > /tmp/dialog.py <<'PY'
import sys, gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk
window = Gtk.Window(title=sys.argv[1], resizable=False)
window.set_size_request(300, 200)
window.show_all()
Gtk.main()
PY
    act "exec_cmd('python3 /tmp/dialog.py $1')" 1.5
}

# Whether the label of an outline, in the paper's colour on the green desk, has its middle there: by default in that of
# a screen without windows.
seen() {
    grim -g "$((${1:-640} - 10)),$((${2:-374} - 20)) 20x40" -t ppm - | tail -c +16 | od -An -v -tu1 -w3 \
        | awk '$1 > 240 { n++ } END { print (n > 200 ? "yes" : "no") }'
}

stay_strip() {
    act 'focus({ workspace = 2 })'
    open a; super s; open b
    end b
    check "switched off, a stack with one window left is a window" "$(stacked a)" 0
    super s; end a; open a
    check "and a workspace remembers none" "$(stacked a), $(remembered)" "0, "
    stay
    open b c d
    to c; stack Left
    check "a stack between two windows" "$(row 2), $(stacked b)" "a b+C d, 2"
    before="$(place b | cut -d, -f3-)"
    end c
    check "one window left is still a stack" "$(row 2), $(stacked b), $(used)" "a B d, 1, b"
    open e
    check "and the next comes to it" "$(row 2), $(stacked e)" "a b+E d, 2"
    end b; end e
    check "the last closes" "$(row 2), $(remembered)" "a d, 2"
    to a; open f
    check "the next begins the stack where it was" "$(row 2), $(stacked f), $(used)" "a F d, 1, f"
    check "as wide, and nothing more is remembered" "$(place f | cut -d, -f3-), $(remembered)" "$before, "
    end f; to d; dialog g
    check "a dialog does not" "$(stacked g), $(remembered)" "0, 2"
    end g; open h
    check "the window after it does" "$(row 2)" "a H d"
    to a; stack Right
    check "a neighbour comes to it" "$(row 2)" "h+A d"
    stack Down
    check "one that is taken out leaves a stack" "$(row 2), $(stacked h) $(stacked a)" "H a d, 1 0"
    to h; end h; open i
    check "at the start of the strip too" "$(row 2)" "I a d"
    super s
    check "Super+S makes it a window" "$(stacked i)" 0
    end i
    check "and nothing is remembered of that" "$(remembered)" ""
}

stay_grid() {
    stay
    act 'focus({ workspace = 3 })'
    # One on the left with the full height, and two on the right.
    open a; act 'layout("preselect r")'
    open b; act 'layout("preselect d")'
    open c; super s
    for title in c b; do
        to "$title"; [ "$(stacked "$title")" = 1 ] || super s
        before="$(place "$title")"
        end "$title"
        check "a stack in a grid closes, $title" "$(remembered)" 3
        open "$title"
        check "and begins again at its place, $title" "$(place "$title"), $(stacked "$title")" "$before, 1"
        super s
    done
    # Of two that share the room it takes half of one.
    to a; super s; end a; open a
    check "it comes to the same side" "$(row 3), $(place a | cut -d, -f1,3)" "b A c, [11,623"
    end a; super s; end b; to c; super s; before="$(place c)"
    end c; open d
    check "alone it has all the room" "$(place d), $(stacked d)" "$before, 1"
}

stay_desktop() {
    stay
    open a b; to b
    # No smaller than the Layouts window can be.
    super s; act 'window.resize({ x = 860, y = 580 })'; act 'window.move({ x = 390, y = 90 })'
    before="$(place b)"
    open c; end b
    check "a stack on a desktop with one window left" "$(place c), $(stacked c)" "$before, 1"
    end c; to a; open d
    check "the next window has its place and size" "$(place d), $(stacked d), $(used)" "$before, 1, d"
    act 'window.fullscreen({ mode = "fullscreen" })'
    end d; open e
    check "also after one that filled the screen" "$(place e), $(stacked e)" "$before, 1"
    end e; to a
    act "exec_cmd('mgem-layout')" 2
    check "one of MGEM's own begins it too" "$(stacked Layouts), $(place Layouts)" "1, $before"
    end Layouts; dialog g
    check "a dialog does not" "$(stacked g), $(remembered)" "0, 1"
    end g a
    # Programs of X11, whose menus are windows to Hyprland.
    act "exec_cmd('kitty -o linux_display_server=x11 --title x')" 1.5
    check "one of X11 does" "$(place x), $(stacked x)" "$before, 1"
}

stay_unseen() {
    stay
    act 'focus({ workspace = 4 })'; lua 'mgem.set("strip")'
    open a s; super s; to a; open b
    # b has come after a, so the stack is between the two.
    to a; act 'layout("swapcol l")' 0.2
    check "a stack in a strip" "$(row 4 | tr ' ' '\n' | grep -c S)" 1
    to s; before="$(row 4)"; end s
    act 'focus({ workspace = 2 })'; open u
    # Hyprland says once more that u is in use, also with the setting off.
    lua "changes = ''
        for _, event in ipairs({ 'workspace.active', 'window.active' }) do
            hl.on(event, function(what)
                local name = what and (what.title or what.name) or 'none'
                if name ~= 'u' then changes = changes .. event .. ' ' .. name .. ' ' end
            end)
        end"
    act "exec_cmd('kitty --title s', { workspace = '4 silent' })" 1.5
    check "one that opens unseen changes neither the workspace nor the keyboard" \
        "$(hyprctl repl 'return changes'), $(used), $(hyprctl -j activeworkspace | jq .id)" ", u, 2"
    check "it waits" "$(stacked s), $(remembered)" "0, 4"
    act 'focus({ workspace = 4 })'
    check "and begins the stack when one goes there" "$(row 4), $(stacked s), $(remembered)" "$before, 1, "
    # Neighbours that go, whose addresses Hyprland can give to others.
    to s; end s
    act 'focus({ workspace = 2 })'
    act "exec_cmd('kitty --title f', { workspace = '4 silent' })" 1.5
    act "window.fullscreen_state({ internal = 2, client = 2, window = 'title:^f\$' })"
    act 'focus({ workspace = 4 })' 0.8
    check "one that fills the screen by then is left alone" \
        "$(hyprctl -j clients | jq '.[] | select(.title == "f").fullscreen'), $(stacked f), $(remembered)" "2, 0, 4"
    end f
    check "its neighbours are remembered" "$(grep -c mgem-beside "$kept")" 1
    end a b
    check "but not when they have closed" "$(grep -c mgem-beside "$kept"), $(remembered)" "0, 4"
    lua 'mgem.stacks.let_go("4")'
    open a s b; to s; [ "$(stacked s)" = 1 ] || super s
    hyprctl -j clients | jq '.[] | select(.workspace.id == 4).pid' | xargs kill; sleep 1
    check "nor when all close at once" "$(grep -c mgem-beside "$kept"), $(remembered)" "0, 4"
}

stay_damaged() {
    stay
    echo 'return { ["2"] = 5, ["3"] = { "mgem-floated", 3 }, [4] = {}, ["5"] = {} }' > "$kept"
    hyprctl reload > /dev/null; sleep 0.5
    for at in 2 3 4 5; do act "focus({ workspace = $at })"; open "w$at"; done
    check "of a damaged file only what is right is used" \
        "$(stacked w2) $(stacked w3) $(stacked w4) $(stacked w5), $(remembered)" "0 0 0 1, "
    echo 'return {' > "$kept"; hyprctl reload > /dev/null; sleep 0.5
    act 'focus({ workspace = 6 })'; open c; super s; end c
    check "and what comes after it is kept" "$(remembered), $(ls "$kept.new" 2> /dev/null)" "6, "
    echo 'hl.window_rule({ match = { title = "^no$" }, group = "deny" })' >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 0.5
    before="$(cat "$kept")"
    open no
    check "a window that a rule keeps out of stacks begins none" "$(stacked no), $(cat "$kept")" "0, $before"
    end no; act 'workspace.toggle_special("own")'; open o; super s
    check "Super+S is for a window over the workspace" "$(stacked o), $(remembered)" "1, 6"
    end o
    # As an mgem-shell from before an update has it.
    toggled() { hyprctl repl 'mgem.desktop_used = true; return tostring(pcall(mgem.stacks.toggle))'; sleep 0.4; }
    act 'focus({ workspace = 6 })'
    check "a shell that does not name the screen will do" "$(toggled), $(remembered)" "true, "
    stay '{"stacksStay": false}'; open p
    check "also with the setting off" "$(toggled), $(stacked p)" "true, 1"
}

stay_screens() {
    stay
    echo 'hl.monitor({ output = "SECOND", mode = "1280x720@60", position = "1280x0", scale = 1 })' >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 0.5
    act 'focus({ workspace = 1 })'; open w
    hyprctl output create headless SECOND > /dev/null; sleep 1
    act 'focus({ monitor = "SECOND" })'; act 'focus({ workspace = 4 })'
    open a; super s
    act 'window.resize({ x = 400, y = 300 })'; act 'window.move({ x = 1720, y = 100 })'
    end a; sleep 0.5
    check "the outline is on the second screen" "$(seen 1920 245), $(remembered)" "yes, 4"
    to w; act 'cursor.move({ x = 1900, y = 600 })'; wlrctl pointer move 5 5; sleep 0.3
    check "the pointer alone is there" "$(hyprctl -j activeworkspace | jq .id), $(used)" "4, w"
    super s
    check "Super+S is for the window in use" "$(stacked w), $(remembered)" "1, 4"
    super s; act 'focus({ workspace = 1 })'; sleep 0.3
    act "exec_cmd('kitty --title s', { workspace = '4 silent' })" 1.5
    check "one that opens there unseen waits" \
        "$(hyprctl -j activeworkspace | jq .id), $(used), $(stacked s), $(remembered)" "1, w, 0, 4"
    to w; act 'cursor.move({ x = 1300, y = 700 })'; wlrctl pointer move 5 5; sleep 0.3
    check "nor does it begin the stack of a window that waits there" \
        "$(hyprctl -j activeworkspace | jq .id), $(used), $(stacked s), $(remembered)" "4, w, 0, 4"
    to s; sleep 0.3
    check "which the keyboard does" "$(place s), $(stacked s)" "[1720,100,400,300], 1"
    end s; act 'cursor.move({ x = 600, y = 400 })'
    hyprctl output remove SECOND > /dev/null; sleep 1.5
    act 'focus({ workspace = 4 })'; sleep 0.5
    check "with the screen gone the outline is on the other" "$(seen 1079 245)" yes
    open b
    check "and the window comes there" "$(place b), $(stacked b)" "[879,100,400,300], 1"
    end b
    echo "hl.monitor({ output = '', mode = 'preferred', position = 'auto', scale = 1.6 })" >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 1.5
    check "on one that has less room it is seen whole" "$(seen 599 245)" yes
    open c
    check "and so is the window" "$(place c | jq -c '[.[0] > 390 and .[0] + .[2] < 800, .[1:]]'), $(stacked c)" "[true,[100,400,300]], 1"
    end c
    act 'focus({ workspace = 5 })'; super s
    check "an empty workspace is not another" "$(remembered)" 4
    act 'focus({ workspace = 4 })'; super s
    check "gone to by key it lets go" "$(remembered)" ""
}

ways() {
    stay
    act 'focus({ workspace = 2 })'
    open a h; super s
    lua 'mgem.hiding.hide()'; end h
    check "a stack that closes while it is hidden is gone" "$(row 2), $(remembered)" "a, "
    open b; super s
    lua 'mgem.hiding.hide()'
    check "a stack is hidden as one, and nothing is remembered" "$(row 2), $(remembered)" "a, "
    open c
    check "so the next window is one like others" "$(stacked c)" 0
    lua 'mgem.hiding.bring_back_all()'
    check "it comes back as a stack" "$(stacked b)" 1
    to b; act 'window.move({ workspace = 4, follow = false })'
    check "it goes to another workspace as one" "$(row 4), $(stacked b), $(remembered)" "B, 1, "
    end b
    check "which remembers it" "$(remembered)" 4
    to c; act 'window.move({ workspace = 4, follow = false })'
    check "a window that is moved there does not begin it" "$(stacked c), $(remembered)" "0, 4"
    act 'focus({ workspace = 4 })'; open d
    check "one that is opened does" "$(stacked d), $(remembered)" "1, "
    act 'focus({ workspace = 4 })'; to d; before="$(row 4)"; end d; act 'focus({ workspace = 5 })'; open w
    act "exec_cmd('kitty --title d', { workspace = '4 silent' })" 1
    act 'focus({ workspace = 4 })'; act 'focus({ workspace = 5 })'
    check "also from another workspace, once one has been there" \
        "$(stacked d), $(row 4), $(used), $(hyprctl -j activeworkspace | jq .id)" "1, $before, w, 5"
    end w
    act 'focus({ workspace = 4 })'
    end d c; lua 'mgem.stacks.let_go("4")'
    act 'focus({ workspace = 2 })'; end a

    open e f; super s; lua 'mgem.float()'
    act 'window.move({ x = 300, y = 200 })'; before="$(place f)"
    end f; to e; open g
    check "a stack that floats in a strip does so again" "$(place g), $(stacked g), $(row 2)" "$before, 1, e G"
    lua 'mgem.float()'; end g
    lua 'mgem.set("grid", "5")'
    check "another workspace gets another mode, and it is kept" "$(remembered)" 2
    lua 'mgem.set("grid")'
    check "its own gets one, and it is forgotten" "$(remembered)" ""
    to e; open h
    check "so the next window is one like others there" "$(stacked h)" 0
    super s; lua 'mgem.set("desktop")'
    act 'window.move({ x = 500, y = 300 })'; before="$(place h)"
    lua 'mgem.set("strip")'
    check "a stack with a window stays one in every mode" "$(stacked h)" 1
    end h; to e; open i
    check "and its place in a strip is begun again" "$(stacked i), $(row 2)" "1, e I"
    lua 'mgem.set("desktop")'
    check "with the one that it had on a desktop" "$(place i)" "$before"
    end e i; lua 'mgem.set("strip")'
    check "an empty desktop forgets it too" "$(seen), $(remembered)" "no, "

    open j; super s
    lua 'hl.config({ group = { auto_group = false } })'
    open k; super s; to j
    check "two stacks beside each other" "$(row 2), $(stacked j) $(stacked k)" "J K, 1 1"
    end j
    lua 'hl.config({ group = { auto_group = true } })'
    to k; open l
    check "the next window comes to the one in use" "$(row 2), $(remembered)" "k+L, 2"
    end k l
    check "the one that went last is remembered" "$(remembered)" 2
    open m n
    check "and is the only one" "$(row 2), $(remembered)" "m+N, "
}

letgo() {
    stay
    act 'focus({ workspace = 2 })'
    check "nothing is on an empty workspace" "$(seen)" no
    open a; super s; end a; sleep 0.5
    check "one that remembers a stack shows its outline" "$(seen), $(remembered)" "yes, 2"
    act 'focus({ workspace = 3 })'; sleep 0.3
    check "but no other" "$(seen)" no
    act 'focus({ workspace = 2 })'
    hyprctl reload > /dev/null; sleep 1
    check "it outlasts a reload" "$(seen), $(remembered)" "yes, 2"
    XDG_CURRENT_DESKTOP=MGEM:Hyprland mgem reload > /dev/null; sleep 2
    check "and one of MGEM" "$(seen), $(remembered)" "yes, 2"
    super s; sleep 0.3
    check "Super+S takes it away" "$(seen), $(remembered)" "no, "
    open b
    check "and the next window is one like others" "$(stacked b)" 0
    super s; end b
    stay '{"stacksStay": false}'
    check "with the setting off it is forgotten" "$(seen), $(remembered)" "no, "
    stay
    check "also when that is on again" "$(seen), $(remembered)" "no, "
    open c; super s; stay '{"stacksStay": false}'
    check "a stack with a window is left as it is" "$(stacked c)" 1
    stay; end c
    act 'focus({ workspace = 1 })'; open d; super s
    act 'window.resize({ x = 500, y = 300 })'; act 'window.move({ x = 700, y = 350 })'; end d
    check "on a desktop it is where the stack was" "$(seen 950 495) $(seen)" "yes no"
    open e; super s; to e
    check "each workspace has its own" "$(remembered)" 2
    end e; open f
    # It has the size of the one before, which left no desktop to click.
    act 'window.resize({ x = 400, y = 300 })'; act 'window.move({ x = 100, y = 100 })'
    open g; super s; end g
    # With other windows there, a click on the desktop comes first.
    point 1200 650; click; sleep 0.3
    super s
    check "on the desktop beside other windows Super+S takes it away too" "$(remembered), $(stacked f)" "2, 0"
}

screens() {
    second() {
        hyprctl output create headless SECOND > /dev/null; sleep 1
        # The first time it is new there. Later it comes back by itself, but without the focus.
        act 'focus({ monitor = "SECOND" })'; act 'focus({ workspace = 4 })'
        [ -z "$(row 4)" ] || to c
    }
    # Whether the stack is whole on the screen, with its frame: on a screen of this size in all.
    inside() {
        hyprctl -j clients | jq --argjson width "$1" --argjson height "$2" '[.[] | select(.grouped != [])
            | .at[0] > 0 and .at[1] > 30 and .at[0] + .size[0] < $width and .at[1] + .size[1] < $height] | unique' | tr -d ' \n'
    }
    echo 'hl.monitor({ output = "SECOND", mode = "1280x720@60", position = "1280x0", scale = 1 })' >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 0.5
    second
    open a; super s; open b c
    act 'window.resize({ x = 400, y = 300 })'; act 'window.move({ x = 1720, y = 100 })'
    check "three on the second screen" "$(row 4), $(places 4)" "a+b+C, 1720,100+400x300"
    hyprctl output remove SECOND > /dev/null; sleep 1.2
    check "they come along when it goes" "$(inside 1280 720)" "[true]"
    second
    act 'window.move({ x = 1720, y = 100 })'
    act 'window.fullscreen({ mode = "maximized" })'
    check "one fills the second screen" "$(places 4)" "1281,57+1278x645"
    hyprctl output remove SECOND > /dev/null; sleep 1.2
    act 'focus({ workspace = 4 })'
    act 'window.fullscreen({ mode = "maximized" })'
    check "also when they filled it" "$(inside 1280 720), $(widths 4)" "[true], 400"
    second
    act 'window.move({ x = 1720, y = 100 })'
    lua 'mgem.set("strip")'
    check "a stack in a strip on the second screen" "$(row 4), $(widths 4)" "a+b+C, 1258"
    hyprctl output remove SECOND > /dev/null; sleep 1.2
    lua 'mgem.set("desktop", 4)'
    check "also when they were laid out meanwhile" "$(inside 1280 720)" "[true]"
    act 'focus({ workspace = 4 })'
    act 'window.move({ x = 860, y = 390 })'
    echo "hl.monitor({ output = '', mode = 'preferred', position = 'auto', scale = 1.6 })" >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 1.2
    check "and stay on a screen that gets smaller" "$(hyprctl -j monitors | jq .[0].scale), $(inside 800 450)" "1.6, [true]"
    act 'window.move({ x = 650, y = 100 })'
    before="$(places 4)"
    hyprctl reload > /dev/null; sleep 1.2
    check "one that is only partly outside stays" "$(places 4)" "$before"
    echo 'hl.monitor({ output = "SECOND", mode = "1280x720@60", position = "1280x0", scale = 1, transform = 1 })' >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 0.5
    second
    act 'window.move({ x = 1400, y = 900 })'
    before="$(places 4)"
    hyprctl reload > /dev/null; sleep 1.2
    check "so does one far down on a screen on its side" "$(places 4)" "$before"
}

case "${1:-}" in
    row) row_of_stacks ;;
    stay) stay_"${2:-}" ;;
    strip | grid | desktop | keys | modes | closing | earlier | order | refused | ways | letgo | screens) "$@" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
