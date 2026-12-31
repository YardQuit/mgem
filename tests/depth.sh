#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session how windows stand out from each other, by the colours in pictures of the screen. Runs
# inside a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives it "point" and "click".
# The parts do not depend on each other and can run in sessions side by side:
#   depth.sh others      windows that are not in use, in light and dark, and with older settings
#   depth.sh frames      that the frame, its letters and the line around it are as dim as the window
#   depth.sh bright      what is never dimmed: a full screen, a film, and what lies over the windows
#   depth.sh question    the window behind a dialog, of Wayland and X11, and how that ends
#   depth.sh own         the same with a question of MGEM's
#   depth.sh gap         the black gap: where it is, and that clicks and the edge work through it
#   depth.sh shapes      the gap with round corners, around windows that let through what is under them, and as they move
#   depth.sh scaled      the gap on a screen at scale 1.25
#   depth.sh modes       values of one mode, windows that move to another workspace, and a change of mode
#   depth.sh screens     two screens with workspaces in different modes
#   depth.sh page        the page in the Control Panel
#   depth.sh again       mgem-frame taken out and put in again while windows are dimmed
#   depth.sh older       without mgem-frame, in a session started with NO_FRAME=1
#   depth.sh rests       that nothing is drawn while nothing happens, in a session started with FRAMES=1
#   depth.sh cost COUNT  what a change of focus and a picture cost with that many windows, such as 1, 6 and 20
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
here="$(cd "$(dirname "$0")" && pwd)"
shot=/tmp/depth.png
# Hyprland's notices would cover the windows.
hyprctl dismissnotify > /dev/null

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.4}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.4}"; }
to() { act "focus({ window = 'title:^$1\$' })" 0.6; }
put() { act "window.move({ x = $2, y = $3, window = 'title:^$1\$' })" 0.5; }
look() { echo "$1" > ~/.config/mgem/settings.json; sleep 1.5; }
# Opens a window of one colour: its title, the colour, the size and the kind, then what goes before the command.
open() { act "exec_cmd([[${6:-} python3 $here/depth.py window $1 $2 ${3:-300} ${4:-200} ${5:-}]])" 1.6; }
of() { hyprctl -j clients | jq -c --arg name "$1" "[.[] | select(.title == \$name)][0] | $2"; }
# Prints the colours of windows near their upper left corner, but out of the shadow of one beside them.
colours() {
    local title places=()
    for title in "$@"; do places+=("$(of "$title" '"\(.at[0] + 60),\(.at[1] + 60)"' | tr -d '"')"); done
    pixels "${places[@]}"
}
# With a second screen as well, the pixels are still units of length.
pixels() { grim -s 1 "$shot"; python3 "$here/depth.py" colours "$shot" "$@"; }
# Does something in Lua right after a picture, and waits less than the 250 ms until a window that is drawn looks by
# itself whether it has changed. So the next picture shows only what has followed from an event.
at_once() { grim "$shot"; sleep 0.3; grim "$shot"; hyprctl eval "$1" > /dev/null; sleep 0.12; }
act_at_once() { at_once "hl.dispatch(hl.dsp.$1)"; }
# Prints a colour with only so many percent of its light.
shaded() {
    printf '%02x%02x%02x\n' $((0x${1:0:2} * $2 / 100)) $((0x${1:2:2} * $2 / 100)) $((0x${1:4:2} * $2 / 100))
}
# Prints the second colour when the first is the same but for rounding, and else the first.
about() {
    local at
    for at in 0 2 4; do
        [ $((0x${1:at:2} - 0x${2:at:2})) -ge -2 ] && [ $((0x${1:at:2} - 0x${2:at:2})) -le 2 ] || { echo "$1"; return; }
    done
    echo "$2"
}
signal() { kill "-$2" "$(of "$1" .pid)"; sleep "${3:-0.6}"; }

# White dimmed by 8 % is eb or ea, by 14 % db, by 25 % bf, by 30 % b2 or b3 and by 40 % 99.
others() {
    open one ffffff; open two ffffff
    put one 100 200; put two 600 200
    check "the window not in use is dimmed a little" "$(colours one two)" "ebebeb ffffff"
    local desk; desk="$(pixels 30,650 600,13)"
    to one
    check "and bright once it is used" "$(colours one two)" "ffffff ebebeb"
    check "the desk and the bar stay" "$(pixels 30,650 600,13)" "$desk"
    look '{"dark": true}'
    check "it is more in dark" "$(colours one two)" "ffffff dbdbdb"
    look '{"dark": false}'
    check "and less again in light" "$(colours one two)" "ffffff ebebeb"
    look '{"dimOthers": 30}'
    check "an older setting counts in light" "$(colours one two)" "ffffff b2b2b2"
    look '{"dimOthers": 30, "dark": true}'
    check "and in dark" "$(colours one two)" "ffffff b2b2b2"
    look '{"dimOthers": 0, "dark": true}'
    check "also when it was off" "$(colours one two)" "ffffff ffffff"
    look '{"depth": [{"name": "light", "others": 0}]}'
    check "off is off" "$(colours one two)" "ffffff ffffff"
}

frames() {
    open one ffffff; open two ffffff
    put one 100 200; put two 600 200
    to one
    read -r x y w < <(of two '"\(.at[0]) \(.at[1]) \(.size[0])"' | tr -d '"')
    # Beside the box in the title, in the line around the window, and the letters of the name. The last two are black in
    # light, and could not become darker.
    parts() { # parts STRENGTH
        look "{\"depth\": [{\"name\": \"light\", \"others\": $1}]}"
        pixels $((x + 40)),$((y - 22))
        look "{\"dark\": true, \"depth\": [{\"name\": \"dark\", \"others\": $1}]}"
        pixels $((x - 1)),$((y + 60))
        python3 "$here/depth.py" lightest "$shot" $((x + w / 2 - 20)) $((y - 24)) 40 16
    }
    local bright dimmed at names=("the title" "the line around the window" "the name in the title")
    bright=($(parts 0)); dimmed=($(parts 30))
    for at in 0 1 2; do
        [ $((0x${bright[at]:0:2})) -gt 64 ] || { echo "FAIL ${names[at]} is too dark to tell: ${bright[at]}"; failed=1; }
        check "${names[at]} is as dim as the window" "$(about "${dimmed[at]}" "$(shaded "${bright[at]}" 70)")" \
            "$(shaded "${bright[at]}" 70)"
    done
}

bright() {
    look '{"depth": [{"name": "light", "others": 30}]}'
    act 'focus({ workspace = 3 })'
    open one ffffff; open two ffffff
    act "window.fullscreen_state({ internal = 0, client = 2, window = 'title:^one\$' })" 0.8
    to two
    check "a full screen within its frame is not dimmed" "$(colours one two)" "ffffff ffffff"
    act "window.fullscreen_state({ internal = 0, client = 0, window = 'title:^one\$' })" 0.8
    to two
    check "and is again when it ends" "$(colours one two)" "b2b2b2 ffffff"
    to one
    act "window.fullscreen({ mode = 'fullscreen', window = 'title:^one\$' })" 0.8
    # Another window over it is in use meanwhile.
    lua "hl.window_rule({ name = 'test-over', match = { title = '^over\$' }, float = true })"
    open over 40c040 200 120; to over
    check "nor is the whole screen under a window in use" \
        "$(pixels 20,700) $(colours over) $(of one .fullscreen) $(hyprctl -j activewindow | jq -r .title)" "ffffff 40c040 2 over"
    act "window.close({ window = 'title:^over\$' })"
    act "window.fullscreen({ mode = 'fullscreen', window = 'title:^one\$' })" 0.8

    act 'focus({ workspace = 1 })'
    lua "hl.window_rule({ name = 'test-film', match = { title = '^film\$' }, content = 'video' })"
    open film ffffff; put film 60 400
    open rest ffffff; put rest 700 400
    check "a window that says it shows a film is not dimmed" "$(colours film rest)" "ffffff ffffff"
    act "window.close({ window = 'title:^film\$' })" 0.5
    act "exec_cmd([[env GDK_BACKEND=x11 python3 $here/frame.py window menu 500 500]])" 1.5
    local menu; menu="$(pixels 520,520)"
    check "a menu of a program of X11 is open" "$([ "$menu" != "$(pixels 480,480)" ] && echo yes)" yes
    look '{"depth": [{"name": "light", "others": 0}]}'
    check "and not dimmed" "$menu" "$(pixels 520,520)"
    look '{"depth": [{"name": "light", "others": 30}]}'
    act "exec_cmd([[env QML_IMPORT_PATH=/usr/share/mgem/qml qs -p $here/made_up_film.qml]])" 2.5
    put player 60 400; to rest; sleep 0.6
    check "nor one that keeps the screen lit" "$(colours player rest)" "ffffff ffffff"
    qs -p "$here/made_up_film.qml" ipc call film stop > /dev/null; sleep 1.2
    check "and is once it no longer does" "$(colours player rest)" "b2b2b2 ffffff"
}

# With $1 before the command, and named $2.
asked() {
    look '{"depth": [{"name": "light", "others": 10, "behind": 40}]}'
    open beside ffffff; put beside 60 120
    open "main" ffffff 400 300 modal "$1"; put main 600 120
    act "window.move({ x = 760, y = 260, window = 'title:^main-ask\$' })"
    check "$2: the dialog dims its window, and no other more" "$(colours main beside main-ask)" "999999 e5e5e5 4040ff"
    to beside
    check "$2: also while another is in use" "$(colours main beside)" "999999 ffffff"
    # A window of X11 says so only when it opens.
    [ "$2" = X11 ] || for wanted in e5e5e5 999999; do
        act_at_once "window.signal({ signal = 28, window = 'title:^main\$' })"
        check "$2: as soon as the dialog says whether it waits" "$(colours main)" "$wanted"
    done
    signal main USR1
    check "$2: hidden, it is over" "$(colours main)" "e5e5e5"
    signal main USR2 1
    check "$2: shown again, it is back" "$(colours main)" "999999"
    signal main HUP
    to main
    check "$2: closed, it is over" "$(colours main)" "ffffff"
    act "window.close({ window = 'title:^main\$' })"
    open tools ffffff 400 300 palette "$1"; put tools 600 120
    act "window.move({ x = 760, y = 260, window = 'title:^tools-tool\$' })"
    to tools-tool
    check "$2: a palette does not dim its window" "$(colours tools beside)" "ffffff e5e5e5"
    act_at_once "focus({ window = 'title:^beside\$' })"
    check "$2: which is dimmed at once when another is used" "$(colours tools beside)" "e5e5e5 ffffff"
    act "window.close({ window = 'title:^tools\$' })"
}

question() {
    asked "" Wayland
    act "window.close({ window = 'title:^beside\$' })"
    asked "env GDK_BACKEND=x11" X11
    open killed ffffff 400 300 modal; put killed 600 120
    kill -KILL "$(of killed .pid)"; sleep 0.8
    to beside
    check "nothing is left when the program dies" "$(colours beside), $(of killed .title)" "ffffff, null"
    look '{"depth": [{"name": "light", "others": 0, "behind": 0}]}'
    open main ffffff 400 300 modal; put main 600 120
    check "off is off, without the half that Hyprland gives" "$(colours main)" "ffffff"
}

own() {
    look '{"depth": [{"name": "light", "shadow": 0, "others": 10, "behind": 40}]}'
    echo text > /tmp/note.txt
    gio open /tmp/note.txt > /dev/null 2>&1; sleep 3
    open beside ffffff; put beside 60 420
    act "window.move({ x = 500, y = 100, window = 'title:^note.txt' })"
    to "note.txt"
    local before; before="$(pixels 520,300)"
    type abc; type -M ctrl -k w -m ctrl; sleep 1.5
    check "MGEM asks before it closes a changed text" "$(of "Not saved" .title)" '"Not saved"'
    act "window.move({ x = 700, y = 420, window = 'title:^Not saved\$' })"
    local behind; behind="$(pixels 520,300)"
    check "its own window is dimmed behind that" "$behind" "$(shaded "$before" 60)"
    check "and no other more" "$(colours beside)" "e5e5e5"
    type -k Escape; sleep 0.8
    check "without the question it is bright" "$(pixels 520,300)" "$before"
    # It opens and goes while another window has the keyboard.
    type -M ctrl -k w -m ctrl; sleep 1.5
    to beside
    act_at_once "window.close({ window = 'title:^Not saved\$' })"
    check "also when it is closed from outside" "$(about "$(pixels 520,300)" "$(shaded "$before" 90)")" "$(shaded "$before" 90)"
    # As MGEM's questions are: only a rule says that it asks. This one never gets the keyboard either.
    lua "hl.window_rule({ name = 'test-quiet', match = { title = '^quiet-tool\$' }, ['mgem_frame:asks'] = true,
        no_initial_focus = true })"
    open quiet ffffff 300 200 palette; put quiet 900 420; to beside
    check "one that is not used dims its window too" "$(colours quiet beside)" "999999 ffffff"
    act_at_once "window.signal({ signal = 10, window = 'title:^quiet\$' })"
    check "until it goes" "$(colours quiet) $(of quiet-tool .title)" "e5e5e5 null"
    act_at_once "window.signal({ signal = 12, window = 'title:^quiet\$' })"
    for _ in $(seq 50); do [ "$(of quiet-tool .title)" = null ] || break; sleep 0.02; done
    check "and from when it comes" "$(colours quiet beside)" "999999 ffffff"
}

gap() {
    look '{"depth": [{"name": "light", "shadow": 0, "others": 0, "gap": 6}], "corners": 0, "frameWidth": 1}'
    open under ffffff 500 300; put under 200 200
    open over 40c040 200 120; put over 600 300
    read -r x y w h < <(of over '"\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"' | tr -d '"')
    # To the left it lies over the other window, to the right over the desk.
    local left=$((x - 5)) right=$((x + w + 5)) middle=$((y + h / 2))
    check "the gap is black over the other window" "$(pixels $left,$middle)" "000000"
    local desk; desk="$(pixels 1250,650)"
    check "and is not over the desk" "$(pixels $right,$middle)" "$desk"
    check "the window has its contents" "$(colours over)" "40c040"
    # A window that lets through what is under it shows the other up to its edge, and then the desk and no gap.
    open glass 4040ff80 200 120; put glass 600 420
    read -r ux uy uw < <(of under '"\(.at[0]) \(.at[1]) \(.size[0])"' | tr -d '"')
    check "the one that lies under has no gap" "$(pixels $((ux + uw + 4)),470)" "$(pixels $((ux + uw + 40)),470)"
    act "window.close({ window = 'title:^glass\$' })"
    to over; act "window.bring_to_top()"
    rm -f /tmp/under-clicks
    point $((x - 4)) $middle; click; sleep 0.4
    check "a click in the gap reaches the window under it" "$(wc -l < /tmp/under-clicks)" 1
    to over; act "window.bring_to_top()"
    # The sizer is in the lower right corner of the frame.
    drag $((x + w - 8)) $((y + h + 8)) $((x + w + 52)) $((y + h + 48))
    # A drag begins after a few pixels.
    check "the edge changes its size as without a gap" \
        "$(of over ".size | .[0] > $((w + 50)) and .[0] <= $((w + 60)) and .[1] > $((h + 30)) and .[1] <= $((h + 40))")" true
    act "window.move({ x = 1150, y = 300, window = 'title:^over\$' })"
    check "at the edge of the screen all is well" "$(hyprctl configerrors | tr -d '\n ')" ""
    act 'focus({ workspace = 3 })'
    open a ffffff; open b ffffff
    read -r x y w < <(of a '"\(.at[0]) \(.at[1]) \(.size[0])"' | tr -d '"')
    check "there is none between the windows of a grid" "$(pixels $((x + w + 5)),$((y + 100)))" "$desk"
    # A window that is dragged floats until it is let go. Here the two meet.
    look '{"depth": [{"name": "light", "others": 0, "gap": 8}], "corners": 0, "gap": 0}'
    read -r x y w h < <(of a '"\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"' | tr -d '"')
    point $((x + w / 2)) $((y + h / 2))
    wtype -M logo -s 2500 -m logo & sleep 0.5
    WAYLAND_DISPLAY=wayland-0 hold 60 40; sleep 0.05; grim "$shot"; wait $!
    read -r x w < <(of a '"\(.at[0]) \(.size[0])"' | tr -d '"')
    # The neighbour's edge, beyond Hyprland's two lines.
    [ "$x" -lt 100 ] && at=$((x + w + 5)) || at=$((x - 6))
    check "none is left when a window is dragged and let go" \
        "$(python3 "$here/depth.py" colours "$shot" $at,$((y + 100))) $(of a .floating)" "ffffff false"
    act 'focus({ workspace = 1 })'
    look '{"depth": [{"name": "light", "shadow": 0, "others": 0}], "corners": 0, "frameWidth": 1}'
    put over 600 300; to over; act "window.bring_to_top()"
    check "off is off" "$(pixels $((600 - 5)),$middle)" "ffffff"
}

# Has the window with the title "bare" open without a frame. The rule asks for all that the one of the mode does, as
# Hyprland applies only those that ask for what has just changed.
bare() {
    lua "hl.window_rule({ name = 'test-bare', match = { title = '^bare\$', workspace = '1', float = true },
        ['mgem_frame:form'] = 'none' })"
}

shapes() {
    look '{"depth": [{"name": "light", "shadow": 0, "others": 0, "gap": 6}], "corners": 14}'
    bare
    open under ffffff 800 500; put under 100 100
    open bare 2040c080 300 200; put bare 400 250; to bare; act "window.bring_to_top()"
    read -r x y w h < <(of bare '"\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"' | tr -d '"')
    local inside; inside="$(pixels $((x + w / 2)),$((y + h / 2)))"
    check "nothing of the gap is under the window" \
        "$(pixels $((x + w / 2)),$((y + 3)) $((x + w / 2)),$((y + h - 4)) $((x + 3)),$((y + h / 2)) $((x + w - 4)),$((y + h / 2)))" \
        "$inside $inside $inside $inside"
    check "the gap is round as the window is, also on its inside" \
        "$(pixels $((x - 6)),$((y - 6)) $((x - 4)),$((y + 40)) $((x + 1)),$((y + 1)))" "ffffff 000000 000000"
    # Windows of a grid without gaps have no shadow, whose room would be around the gap as well.
    look '{"depth": [{"name": "light", "others": 0, "gap": 8}], "corners": 0, "gap": 0}'
    act 'focus({ workspace = 3 })'
    open tile ffffff; open loose 40c040 260 160
    lua 'mgem.float()' 1; put loose 1284 300
    check "the gap is seen where the window is just beyond the edge of the screen" "$(pixels 1278,380 1270,380)" \
        "000000 ffffff"
}

scaled() {
    # A scale that was set by Lua alone goes with the next change of a setting.
    sed -i 's/scale = 1 /scale = 1.25 /' ~/.config/mgem/hyprland.lua
    look '{"depth": [{"name": "light", "shadow": 0, "others": 0, "gap": 6}], "corners": 0}'
    check "the scale is 1.25" "$(hyprctl -j monitors | jq '.[0].scale')" 1.25
    bare
    open under ffffff 900 440; put under 40 60
    open bare 101010 200 120
    local at found=()
    for at in 0 1 2 3 4; do
        put bare $((300 + at)) $((180 + at))
        grim "$shot"
        found+=("$(python3 "$here/depth.py" seams "$shot" $(of bare '"\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"' | tr -d '"') 1.25)")
    done
    check "nothing shines through between the window and its gap" "${found[*]}" "0 0 0 0 0"
}

again() {
    local plugin=/usr/lib64/mgem/mgem-frame.so
    look '{"depth": [{"name": "light", "others": 30, "behind": 40, "gap": 6}]}'
    open one ffffff; open two ffffff 300 200 modal; put one 100 200; put two 700 200
    act "window.move({ x = 760, y = 500, window = 'title:^two-ask\$' })"
    check "windows are dimmed" "$(colours one two)" "b2b2b2 999999"
    hyprctl plugin unload "$plugin" > /dev/null; sleep 1
    check "the session goes on without the plugin" "$(hyprctl -j clients | jq length)" 3
    hyprctl plugin load "$plugin" > /dev/null; sleep 1.5
    check "with it they are as before" "$(colours one two)" "b2b2b2 999999"
    # What is waiting then must not be run.
    for _ in 1 2 3; do
        hyprctl --batch "eval hl.dispatch(hl.dsp.focus({ window = 'title:^one\$' })) ; plugin unload $plugin" > /dev/null
        sleep 0.5; hyprctl plugin load "$plugin" > /dev/null; sleep 1
        to two-ask
    done
    check "also when it goes in the middle of a change" "$(colours one two)" "b2b2b2 999999"
}

modes() {
    look '{"depth": [{"name": "light", "others": 10}, {"name": "light-strip", "others": 30}, {"name": "light-grid", "others": 0}]}'
    act 'focus({ workspace = 2 })'
    open one ffffff; open two ffffff
    check "a strip has its own" "$(colours one two)" "b2b2b2 ffffff"
    mgem mode grid; sleep 0.8
    check "that changes with the mode at once" "$(colours one two)" "ffffff ffffff"
    at_once 'mgem.set("strip")'
    check "and back" "$(colours one two)" "b2b2b2 ffffff"
    act "window.move({ workspace = 1, follow = false, window = 'title:^one\$' })"
    act 'focus({ workspace = 1 })'
    open three ffffff; put three 700 200; put one 100 200
    check "a window that moves gets those of the desktop" "$(colours one three)" "e5e5e5 ffffff"
    look '{"depth": [{"name": "light", "others": 0, "shadow": 60}, {"name": "light-desktop", "shadow": 0}], "gap": 20}'
    local desk; desk="$(pixels 30,650)"
    # Under the frame, whose edge is 17 high.
    check "a mode can be without shadows" "$(pixels 950,430)" "$desk"
    act 'focus({ workspace = 2 })'
    read -r x y w h < <(of two '"\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"' | tr -d '"')
    local under; under="$(pixels $((x + w / 2)),$((y + h + 12)))"
    check "while the others have theirs" "$([ "$under" != "$desk" ] && echo darker)" darker
    look '{"depth": [{"name": "light", "others": 10}, {"name": "light-grid", "others": 30}]}'
    act "focus({ workspace = 'name:elsewhere' })"
    open four ffffff; open five ffffff
    check "a workspace without a number has those of a grid" "$(colours four five)" "b2b2b2 ffffff"
    check "nothing is wrong with the config" "$(hyprctl configerrors | tr -d '\n ')" ""
}

screens() {
    hyprctl output create headless OTHER > /dev/null; sleep 1
    lua "hl.monitor({ output = 'OTHER', mode = '1280x720@60', position = '1280x0', scale = 1 })" 1
    look '{"depth": [{"name": "light", "others": 10}, {"name": "light-strip", "others": 30}]}'
    local first; first="$(hyprctl -j monitors | jq -r '.[] | select(.name != "OTHER") | .name')"
    act "focus({ monitor = '$first' })"; act 'focus({ workspace = 1 })'
    open one ffffff; open two ffffff; put one 100 200; put two 700 200
    act "focus({ monitor = 'OTHER' })"; mgem mode strip; sleep 0.8
    open three ffffff; open four ffffff
    check "each screen has the values of its mode, and the window used last on the other stays bright" \
        "$(colours one two three four)" "e5e5e5 ffffff b2b2b2 ffffff"
    to two
    check "from the other side as well" "$(colours one two three four)" "e5e5e5 ffffff b2b2b2 ffffff"
    # The windows here are seen once that workspace goes to the first screen, while "two" keeps the keyboard.
    local hidden; hidden="$(of three .workspace.id)"
    act "focus({ monitor = 'OTHER' })"; act 'focus({ workspace = 7 })'; open five ffffff
    to two
    act_at_once "workspace.move({ workspace = 7, monitor = '$first' })"
    check "a window that comes into view is as it is to be at once" \
        "$(colours three four) $(of three .workspace.id)" "b2b2b2 ffffff $hidden"
}

page() {
    kept() { jq -c .depth ~/.config/mgem/settings.json; }
    open under ffffff 1200 600; put under 40 60
    mgem-control > /tmp/control.log 2>&1 & sleep 3
    local title; title="$(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-control") | .title')"
    read -r x y h < <(of "$title" '"\(.at[0]) \(.at[1]) \(.size[1])"' | tr -d '"')
    check "the window under the Control Panel is dimmed as usual" "$(colours under)" "ebebeb"
    type "black gap"; type -k Return; sleep 0.3; type -k End; sleep 1.5
    grim /mgem/.project/tools/check/depth-page-light.png
    check "the gap is set for light alone" "$(kept)" '[{"name":"light","gap":8}]'
    check "and is seen at once" "$(pixels $((x - 5)),$((y + h / 2)))" "000000"
    type -M ctrl f -m ctrl; type "windows not in use"; type -k Return; sleep 0.3; type -k Home; sleep 1.5
    check "so is the dimming" "$(kept) $(colours under)" '[{"name":"light","gap":8,"others":0}] ffffff'
    mgem dark; sleep 1.5
    grim /mgem/.project/tools/check/depth-page-dark.png
    check "dark has its own" "$(colours under) $([ "$(pixels $((x - 5)),$((y + h / 2)))" = 000000 ] || echo open)" "dbdbdb open"
    type -k Escape; sleep 1.5
    check "Cancel takes all of it back" "$(kept 2> /dev/null)" null
    check "there are no complaints" "$(grep -E "WARN|ERROR" /tmp/control.log | grep "qml")" ""
}

older() {
    look '{"depth": [{"name": "light", "others": 30, "behind": 25}, {"name": "light-strip", "others": 0}]}'
    check "the config has no mistake" "$(hyprctl configerrors | tr -d '\n ')" ""
    check "the file says what waits" "$(jq -c .depth ~/.local/state/mgem/modes.json)" false
    open one ffffff; open two ffffff; put one 100 200; put two 700 200
    check "windows not in use are dimmed as for all modes" "$(colours one two)" "b2b2b2 ffffff"
    # The page says what waits, or not where the file says that the plugin can do it.
    panel() { # panel PICTURE
        mgem-control > /tmp/control.log 2>&1 & sleep 3
        type "windows not in use"; type -k Return; sleep 1; grim "$1"
        type -k Escape; type -k Escape; sleep 1.5
    }
    panel /tmp/waits.png; panel /tmp/waits-still.png
    sed -i 's/"depth": false/"depth": true/' ~/.local/state/mgem/modes.json
    panel /tmp/able.png
    differ() { python3 "$here/depth.py" differ /tmp/waits.png "$1" 200 40 880 660; }
    # The cursor in the box blinks.
    check "the page in the Control Panel says what waits" \
        "$([ "$(differ /tmp/waits-still.png)" -lt 300 ] && echo alike) $([ "$(differ /tmp/able.png)" -gt 1000 ] && echo otherwise)" \
        "alike otherwise"
}

rests() {
    grep -q 'wl_surface' /tmp/hyprland.log || { echo "Start the session with FRAMES=1." >&2; exit 2; }
    look '{"mainsDim": 0, "mainsOff": 0, "lockAfter": 0, "depth": [{"name": "light", "gap": 6}]}'
    open one ffffff; open two ffffff 300 200 modal; put one 100 200; put two 300 250
    sleep 4
    local before; before="$(grep -cE 'wl_surface[#@][0-9]+\.commit' /tmp/hyprland.log)"
    sleep 10
    local drawn=$(($(grep -cE 'wl_surface[#@][0-9]+\.commit' /tmp/hyprland.log) - before))
    # The clock can change its minute meanwhile.
    if [ "$drawn" -le 2 ]; then echo "PASS nothing is drawn"; else echo "FAIL nothing is drawn: $drawn pictures"; failed=1; fi
}

cost() {
    local count=0 wanted="${1:?how many windows}" pid ticks before at
    pid="$(hyprctl -j instances | jq '.[0].pid')"
    ticks() { awk '{ print $14 + $15 }' "/proc/$pid/stat"; }
    # Something that moves, so that there is a picture at each turn of the screen.
    act "exec_cmd([[env QML_IMPORT_PATH=/usr/share/mgem/qml qs -p $here/made_up_film.qml]])" 2.5
    put player 950 450
    while [ "$count" -lt "$wanted" ]; do
        count=$((count + 1)); open "w$count" ffffff 260 180
        put "w$count" $((count * 47 % 900 + 20)) $((count * 31 % 400 + 60))
    done
    # Off first, then with all of it.
    for settings in '{"depth": [{"name": "light", "others": 0, "behind": 0}]}' \
        '{"depth": [{"name": "light", "others": 8, "behind": 25, "gap": 6}]}'; do
        look "$settings"
        before="$(ticks)"
        for at in $(seq 100); do
            hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'title:^w$((at % count + 1))\$' }))" > /dev/null
            sleep 0.03
        done
        echo "COST $wanted windows, $settings: $((($(ticks) - before) * 10)) ms of processor for 100 changes of focus"
        before="$(ticks)"
        sleep 10
        echo "COST $wanted windows, $settings: $((($(ticks) - before) * 10)) ms for 10 s of pictures"
    done
}

case "${1:-}" in
    others | frames | bright | question | own | gap | shapes | scaled | modes | screens | page | again | older | rests | \
        cost) "$@" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
