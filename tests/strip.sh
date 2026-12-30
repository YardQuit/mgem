#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session how wide the windows of a strip are. Runs inside a session on a
# screen of 1280 x 720 at scale 1, started by "dev session", which gives it "type". The parts do not depend on each other and can run in
# sessions side by side:
#   strip.sh widths    one, two and three side by side, and a change while windows are open
#   strip.sh key       the key that gives them the same width again, and what undoes a width
#   strip.sh few       fewer windows than the number, as they open and close
#   strip.sh full      a window that fills the screen meanwhile
#   strip.sh screens   a number of its own for a second screen, which exists only in memory
#   strip.sh moved     windows and workspaces that go to a screen with another number
#   strip.sh bare      what is left of it without mgem-frame: started with NO_FRAME=1
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes settings, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.5}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.5}"; }
# Waits for each window, which takes the focus when it comes: on a busy machine that can be later than what follows.
open() {
    local title
    for title in "$@"; do
        act "exec_cmd('kitty --title $title')" 0
        for _ in $(seq 100); do
            hyprctl -j activewindow | jq -e --arg title "$title" '.title == $title' > /dev/null && break
            sleep 0.1
        done
        sleep 0.5
    done
}
look() { echo "$1" > ~/.config/mgem/settings.json; sleep 1.3; }
# Hyprland rounds where a window starts and ends, so of equal columns some are a pixel wider.
# Prints where the windows of a workspace are from left to right, each as "left+width".
places() {
    hyprctl -j clients | jq -r --arg name "$1" \
        '[.[] | select(.workspace.name == $name and (.floating | not))] | sort_by(.at[0]) | map("\(.at[0])+\(.size[0])") | join(" ")'
}
# Prints how many windows of a workspace are seen whole on its screen, and how many are cut at an edge.
seen() {
    local screen
    screen=$(hyprctl -j workspaces | jq -r --arg name "$1" '.[] | select(.name == $name).monitor')
    read -r left right < <(hyprctl -j monitors | jq -r --arg name "$screen" \
        '.[] | select(.name == $name) | "\(.x) \(.x + (.width / .scale | floor))"')
    hyprctl -j clients | jq -r --arg name "$1" --argjson left "$left" --argjson right "$right" \
        '[.[] | select(.workspace.name == $name and (.floating | not)) | [.at[0], .at[0] + .size[0]]]
        | "\(map(select(.[0] >= $left and .[1] <= $right)) | length) whole, \(map(select((.[0] < $left and .[1] > $left)
        or (.[0] < $right and .[1] > $right))) | length) cut"'
}
# Prints the widths of the windows of a workspace, from left to right.
widths() { places "$1" | grep -o '+[0-9]*' | tr -d + | paste -sd' '; }

widths_of_one_two_three() {
    env -u WAYLAND_DISPLAY Hyprland --verify-config --config /usr/share/mgem/hypr/mgem.lua > /tmp/verify.log 2>&1
    check "Hyprland can check the config without a screen" "$?" 0
    act 'focus({ workspace = 2 })'
    open one
    check "a window alone fills the screen, with the gap at the edges" "$(places 2)" "11+1258"
    open two three four
    check "two share the screen, as at first" "$(places 2)" "-1259+623 -624+623 11+623 646+623"
    act 'focus({ window = "title:^one$" })'
    check "from the start of the strip" "$(seen 2), $(widths 2)" "2 whole, 0 cut, 623 623 623 623"
    act 'focus({ window = "title:^four$" })'
    check "and at its end" "$(places 2)" "-1259+623 -624+623 11+623 646+623"
    look '{"stripWindows": 3}'
    check "three at once, with the window in use still seen" "$(seen 2): $(places 2)" \
        "3 whole, 0 cut: -412+411 11+411 434+412 858+411"
    act 'focus({ window = "title:^one$" })'
    check "and from the start" "$(places 2)" "11+411 434+412 858+411 1281+411"
    look '{"stripWindows": 1}'
    check "one at a time" "$(seen 2), $(widths 2)" "1 whole, 0 cut, 1258 1258 1258 1258"
    look '{"stripWindows": 2}'
    check "and two again" "$(seen 2), $(widths 2)" "2 whole, 0 cut, 623 623 623 623"
    # A number that is changed while the strip is not in view holds there too.
    act 'focus({ workspace = 1 })'
    look '{"stripWindows": 3}'
    check "also on a workspace that is not in view" "$(hyprctl -j activeworkspace | jq .id), $(widths 2)" \
        "1, 411 412 411 411"
}

key() {
    look '{"stripWindows": 3}'
    act 'focus({ workspace = 2 })'
    open one two
    check "two share the screen where there is room for three" "$(places 2)" "11+623 646+623"
    act 'window.resize({ x = 100, y = 0, relative = true })'
    type -M logo -k w -m logo; sleep 0.5
    check "Super+W shares the screen between two" "$(places 2)" "11+623 646+623"
    open three
    act 'focus({ window = "title:^one$" })'
    act 'window.resize({ x = 150, y = 0, relative = true })'
    local wide
    wide="$(widths 2 | cut -d' ' -f1)"
    check "one is made wider" "$((wide > 500))" 1
    hyprctl reload config-only > /dev/null; sleep 1
    check "which holds when the settings are read again" "$(widths 2 | cut -d' ' -f1)" "$wide"
    lua 'mgem.share()'
    check "the key undoes it" "$(seen 2): $(places 2)" "3 whole, 0 cut: 11+411 434+412 858+411"
    open four
    act 'focus({ window = "title:^two$" })'
    act 'window.resize({ x = 150, y = 0, relative = true })'
    lua 'mgem.share()'
    check "with four, three are seen whole" "$(seen 2), $(widths 2)" "3 whole, 0 cut, 411 412 411 411"
    act 'window.resize({ x = 150, y = 0, relative = true })'
    look '{"stripWindows": 2}'
    check "a new number undoes it too" "$(widths 2)" "623 623 623 623"

    act 'focus({ workspace = 3 })'
    open five six
    local before
    before="$(places 3)"
    lua 'mgem.share()'
    check "the key leaves a grid alone" "$(places 3)" "$before"
    lua 'mgem.set("strip")'
    check "which gets the widths when it becomes a strip" "$(widths 3)" "623 623"
}

few() {
    look '{"stripWindows": 3}'
    act 'focus({ workspace = 2 })'
    open one
    check "one window fills the screen" "$(places 2)" "11+1258"
    open two
    check "two have half each" "$(places 2)" "11+623 646+623"
    open three
    check "three a third" "$(places 2)" "11+411 434+412 858+411"
    open four
    check "of four, three are seen whole" "$(seen 2), $(widths 2)" "3 whole, 0 cut, 411 411 412 411"
    act 'window.close()'
    check "and the three that are left" "$(seen 2): $(widths 2)" "3 whole, 0 cut: 411 412 411"
    act 'window.close()'
    check "two share the screen again" "$(places 2)" "11+623 646+623"
    act 'window.move({ workspace = 3, follow = false })'
    check "one that goes to another workspace leaves its room" "$(places 2)" "11+1258"
    act 'focus({ workspace = 3 })'; act 'window.move({ workspace = 2, follow = false })'
    check "and gets half when it comes back" "$(places 2)" "11+623 646+623"
    # One that closes on a workspace that is not in view does not take the keyboard there.
    act 'focus({ workspace = 1 })'
    kill "$(hyprctl -j clients | jq '.[] | select(.title == "one").pid')"; sleep 0.8
    check "also on one that is not in view" "$(places 2), $(hyprctl -j activeworkspace | jq .id)" "11+1258, 1"
}

full() {
    act 'focus({ workspace = 2 })'
    open one two three
    # Prints whether the window in use fills the screen, and which one it is.
    state() { hyprctl -j activewindow | jq -r '"\(.fullscreen) \(.title)"'; }
    act 'window.fullscreen({ mode = "fullscreen" })' 0.8
    check "a window fills the screen" "$(state)" "2 three"
    look '{"stripWindows": 3}'
    check "a new number leaves it full" "$(state)" "2 three"
    type -M logo -k w -m logo; sleep 0.6
    check "and so does Super+W" "$(state)" "2 three"
    act 'window.fullscreen({ mode = "fullscreen" })' 0.8
    type -M logo -k w -m logo; sleep 0.6
    check "back in the strip it has its part" "$(state): $(seen 2), $(widths 2)" "0 three: 3 whole, 0 cut, 411 412 411"
}

# A second screen of 1920 x 1080 at scale 1.5, so 1280 x 720 too, with a number of its own.
second() {
    # In the file of one's own, so that it holds when the settings are read again.
    echo 'hl.monitor({ output = "SECOND", mode = "1920x1080@60", position = "1280x0", scale = 1.5 })' \
        >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 0.5
    hyprctl output create headless SECOND > /dev/null; sleep 1
    look '{"stripWindows": 2, "stripScreens": [{"name": "SECOND", "windows": 3}]}'
    lua 'mgem.set("strip", "4")'
    act 'focus({ monitor = "SECOND" })'
    act 'focus({ workspace = 4 })'
    act 'workspace.move({ workspace = 4, monitor = "SECOND" })'
    act 'focus({ workspace = 4 })'
}

screens() {
    second
    open a b c d
    check "new windows have the number of their screen" "$(seen 4), $(widths 4)" "3 whole, 0 cut, 411 411 412 411"
    act 'focus({ monitor = "WAYLAND-1" })'
    act 'focus({ workspace = 2 })'
    open e f g
    check "and of the other screen" "$(seen 2), $(widths 2)" "2 whole, 0 cut, 623 623 623"
    act 'window.resize({ x = -100, y = 0, relative = true })'
    act 'focus({ monitor = "SECOND" })'
    act 'window.resize({ x = -100, y = 0, relative = true })'
    lua 'mgem.share()'
    check "the key goes by the screen in use" "$(widths 4)" "411 411 412 411"
    act 'focus({ monitor = "WAYLAND-1" })'
    lua 'mgem.share()'
    check "on either" "$(widths 2)" "623 623 623"
    look '{"stripWindows": 2, "stripScreens": [{"name": "SECOND", "windows": 4}]}'
    check "a new number for one screen leaves the keyboard where it was" \
        "$(widths 4), $(hyprctl -j activeworkspace | jq -r .name), $(hyprctl -j activewindow | jq -r .title)" \
        "306 305 306 305, 2, g"
}

# Hyprland by itself lays out only the strip in view, and any other when it comes into view.
bare() {
    look '{"stripWindows": 2}'
    act 'focus({ workspace = 2 })'
    open one two three
    check "in view the number holds" "$(seen 2), $(widths 2)" "2 whole, 0 cut, 623 623 623"
    look '{"stripWindows": 3}'
    check "and a new one" "$(widths 2)" "411 412 411"
    act 'focus({ workspace = 1 })'
    look '{"stripWindows": 2}'
    act 'focus({ workspace = 2 })' 0.8
    check "one that was not in view follows when it is" "$(widths 2)" "623 623 623"
}

moved() {
    second
    open a b c
    act 'focus({ monitor = "WAYLAND-1" })'
    act 'focus({ workspace = 2 })'
    open e f g
    act 'window.move({ workspace = 4, follow = false })'
    check "a window has the number of the screen that it goes to" "$(widths 4)" "412 411 411 412"
    act 'focus({ workspace = 4 })'
    act 'workspace.move({ workspace = 4, monitor = "WAYLAND-1" })' 1
    check "a workspace has the number of the screen that it goes to" "$(widths 4)" "623 623 623 623"
    act 'workspace.move({ workspace = 4, monitor = "SECOND" })' 1
    check "and back" "$(widths 4)" "411 412 411 411"
    hyprctl output remove SECOND > /dev/null; sleep 1.2
    check "also when its screen is pulled out" "$(widths 4)" "623 623 623 623"
}

case "${1:-}" in
    widths) widths_of_one_two_three ;;
    key | few | full | screens | moved | bare) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
