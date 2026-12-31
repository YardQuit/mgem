#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that nobody is shut out by their settings, and the ways back:
#   reset.sh key       the keys that nobody can take away, and the window that they open, when nothing else is left
#   reset.sh console   "mgem reset" without a session, as on a text console, while one runs
#   reset.sh damaged   files for Hyprland that are damaged or of another version, and one's own that fails
#   reset.sh start     two sessions that fail, and the third with the usual settings
#   reset.sh screens   a file of one's own that switches every screen off
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives it "point",
# "click" and "type", and with the helpers built. safe_start.sh tests what counts as a fault, and Go's tests the moving
# of files.
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
config=~/.config/mgem state=~/.local/state/mgem

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-reset-$1.png" 2> /dev/null; }
binds() { hyprctl -j binds | jq -r '.[].description | select(. != "")' | sort -u; }
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
layouts() { hyprctl getoption -j input:kb_layout | jq -r .str; }
# The font of the look that Hyprland was given.
font() { sed -n 's/^    font = "\(.*\)",$/\1/p' $state/hyprland-look.lua; }
# Clicks in the open window for the usual settings, at a place in it; one below zero counts from the other side. The
# mouse of "point" goes by pixels, which are not Hyprland's when the scale is another than one.
at() {
    local left top width height x y scale
    read -r left top width height < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-control") | .at + .size | join(" ")')
    scale=$(hyprctl -j monitors | jq '.[0].scale | floor')
    outer pointer move 1 1 # after a change of the scale Hyprland says where it was until it moves
    IFS=', ' read -r x y < <(hyprctl cursorpos)
    outer pointer move $(((left + $1 + ($1 < 0 ? width : 0) - x) * scale)) $(((top + $2 + ($2 < 0 ? height : 0) - y) * scale))
    click; sleep "${3:-0.4}"
}
# The colour of the paper of that window, near its lower left corner.
paper() {
    grim -t ppm -g "$(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-control") |
        "\(.at[0] + 12),\(.at[1] + .size[1] - 12) 1x1"')" - | tail -c 3 | od -An -tx1 | tr -d ' '
}
way_back() { type -M logo -M ctrl -M shift -k BackSpace -m shift -m ctrl -m logo; sleep "${1:-2.5}"; }
# Everything that can be made hard: no keys, a bar with nothing in it, colours that cannot be told apart, and a font
# that is not there.
mess() {
    mkdir -p ~/.local/share/mgem/themes
    jq -n '([("paper", "ink", "accent", "accentInk", "dim", "desk") | {(.): "#000000"}] | add)
        | {name: "Dark night", light: ., dark: .}' \
        > ~/.local/share/mgem/themes/green.json
    jq -n '{font: "No such font", fontSize: 20, gap: 32, layouts: "ru",
        barHidden: "workspaces,vpn,layout,volume,battery,clock,awake,notices,background"}' > $config/settings.json
    binds | jq -R 'select(startswith("mgem: ")) | {(.[6:]): []}' | jq -s '{keys: add}' > $config/shortcuts.json
    # The screen of the test is small, so it stays at scale 1. The keyboard of "type" has its keys in other places than
    # a real one.
    printf '%s\n' 'hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })' \
        'hl.config({ input = { resolve_binds_by_sym = true } })' \
        'for _, keys in ipairs({ "SUPER + C", "SUPER + CTRL + SHIFT + BackSpace" }) do hl.unbind(keys) end' > $config/hyprland.lua
    sleep 1.5; hyprctl reload > /dev/null; sleep 1
}

case "$1" in
key)
    cp $config/hyprland.lua /tmp/before.lua
    mess
    check "every key that can go has gone" "$(binds | paste -sd,)" "mgem: drag,mgem: power,mgem: stretch,mgem: usual"
    type -M logo c -m logo; sleep 1
    check "such as that of the Control Panel" "$(titles)" ""
    picture mess
    way_back
    check "but one opens the usual settings" "$(titles)" "Control Panel/Usual settings/"
    check "the window has the keyboard" "$(hyprctl -j activewindow | jq -r .class)" mgem-control
    # Escape has to close it over a window that fills the screen, also when Hyprland's settings are read again.
    type -k Escape; kitty sh -c 'sleep 60' > /dev/null 2>&1 & kitty=$!; sleep 2
    hyprctl dispatch 'hl.dsp.window.fullscreen({})' > /dev/null; sleep 0.5
    way_back; type -k Escape; sleep 0.5
    check "over a full screen it has the keyboard" "$(hyprctl -j clients | jq -r '[.[].class] | join(" ")')" kitty
    way_back; hyprctl reload > /dev/null; sleep 0.8; type -k Escape; sleep 0.5
    check "also after Hyprland's settings were read again" "$(hyprctl -j clients | jq -r '[.[].class] | join(" ")')" kitty
    kill $kitty; sleep 0.5; way_back
    check "it has the usual colours" "$(paper)" fafafa
    jq '.dark = true' $config/settings.json > /tmp/dark.json && cp /tmp/dark.json $config/settings.json; sleep 1
    check "and those of dark mode where that was chosen" "$(paper)" 080d15
    picture window
    at 80 383; picture chosen
    at -60 -32 3; picture done
    check "all is as usual again" "$(ls $config) $(font) $(layouts)" " Cascadia Mono NF us"
    # The scale is now two, so that the window has to be smaller than it would.
    # Without the file above "type" has no keys of the desktop.
    type -k Escape; mgem-control --usual > /dev/null 2>&1 & sleep 3
    check "the window is whole on a small screen" "$(hyprctl -j clients |
        jq '.[] | .at[1] > 27 and .at[1] + .size[1] < 360 and .at[0] > 0 and .at[0] + .size[0] < 640')" true
    picture small
    check "and has its keys" "$(binds | grep -cE 'mgem: (terminal|control|files|leave)$')" 4
    check "what was there is kept" "$(ls $state/reset/*/ 2>&1 | paste -sd ' ')" "green.json hyprland.lua settings.json shortcuts.json"
    at 80 -32 3; picture undone
    check "and comes back" "$(font) $(binds | grep -c 'mgem: files')" "No such font 0"
    mgem reset --undo --yes > /dev/null; sleep 2
    check "to go again" "$(font) $(binds | grep -c 'mgem: files')" "Cascadia Mono NF 1" ;;
console)
    mess
    check "a password can be typed with one of the layouts" "$(layouts)" ru,us
    console() { env -i HOME="$HOME" PATH=/mgem/bin:/usr/bin TERM=linux "$@"; }
    console mgem reset keyboard <<< n > /tmp/said 2>&1
    check "without a yes nothing happens" "$? $(layouts)" "1 ru,us"
    console mgem reset keyboard <<< y > /tmp/said 2>&1; sleep 1.5
    check "the session follows what is done on a text console" "$(layouts) $(font)" "us No such font"
    # A folder with settings that is a link to one's own store of them.
    mv $config ~/store; ln -s ~/store $config
    before="$(cd ~/store && sha256sum *)"
    check "a part of what is behind a link is not touched" \
        "$(console mgem reset look --yes 2>&1 | grep -c 'is a link') $(cd ~/store && sha256sum *)" "1 $before"
    console mgem reset all --yes > /tmp/said 2>&1; sleep 0.5
    check "all moves the link, and says what the session needs" \
        "$(ls $config | wc -l) $(grep -c 'mgem reload' /tmp/said) $(cd ~/store && sha256sum *)" "0 1 $before"
    mgem reload; sleep 2
    check "then it follows" "$(font)" "Cascadia Mono NF"
    console mgem reset --undo --yes > /dev/null; mgem reload; sleep 2
    check "and has the link again" "$(readlink $config) $(font)" "$HOME/store No such font" ;;
damaged)
    whole="$(binds | wc -l)"
    # A name of a file and what is in it.
    try() {
        cp "$1" /tmp/kept 2> /dev/null
        printf '%s\n' "$2" > "$1"; hyprctl reload > /dev/null; sleep 0.4
        echo "$(binds | wc -l) $(hyprctl configerrors | grep -c .)"
        cp /tmp/kept "$1" 2> /dev/null || rm "$1"
    }
    for text in 'return { gap = "x", shadow = {}, dim_others = true, font = 3, corners = false }' \
        'return { pointers = { 3 }, strip_screens = { a = "b" } }' \
        'return { pointers = { { name = {} }, {} }, strip_layouts = { ["2"] = 5, ["3"] = { "a" }, ["4"] = {} } }' \
        'return { depth = { all = { 1/0, 0/0, 1e300, -5 }, strip = { 400, 8, 25, 0 }, grid = 3, desktop = { "a" } } }' \
        'return 5' 'return {' 'error("no")' \
        'return { layouts = {}, title_style = {}, later = {}, [1] = 2 }'; do
        check "a look like $text" "$(try $state/hyprland-look.lua "$text")" "$whole 0"
    done
    for text in 'return { 4, { output = {} }, {} }' 'return 7'; do
        check "screens like $text" "$(try $state/hyprland-screens.lua "$text")" "$whole 0"
    done
    # Hyprland tells of this one by itself.
    check "a screen with a mode that is none" "$(try $state/hyprland-screens.lua 'return { { output = "A", mode = {} } }')" "$whole 1"
    for text in 'return { lists = { terminal = 5, files = { 5 }, control = { {} } } }' \
        'return { own = { 3, {}, { keys = 5, command = "x" }, { keys = "SUPER + Z" } } }' \
        'return { lists = 3, keys = 4, own = 5 }' 'return { keys = { terminal = {}, mode = 3 } }'; do
        check "keys like $text" "$(try $state/hyprland-keys.lua "$text")" "$whole 0"
    done
    for text in 'error("mine")' 'hl.unbind("SUPER + CTRL + SHIFT + BackSpace") nothing.there()' 'while true do end'; do
        said="$(try $config/hyprland.lua "$text")"
        check "a file of one's own like $text keeps the keys, and is told of" \
            "${said% *} $([ "${said#* }" -gt 0 ] && echo told)" "$whole told"
    done ;;
start)
    export HOME=/tmp/person XDG_RUNTIME_DIR=/tmp/person-run
    unset HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP
    config=$HOME/.config/mgem state=$HOME/.local/state/mgem
    mkdir -p $config $state; mkdir -m 700 $XDG_RUNTIME_DIR; ln -s /run/user/dev/wayland-0 $XDG_RUNTIME_DIR/wayland-0
    echo '{"theme":"night","gap":30}' > $config/settings.json
    echo 'hl.on("hyprland.start", function() os.exit(1) end)' > $config/hyprland.lua
    for time in first second; do
        WAYLAND_DISPLAY=wayland-0 timeout 30 mgem-session > /tmp/session-$time.log 2>&1
        check "the $time ends by itself, back to the login screen" "$?" 0
    done
    check "both are counted" "$(wc -l < $state/faults)" 2
    # What the session itself keeps is left out: the count, and the settings that it puts back for other desktops.
    own() {
        (cd $HOME && find .config/mgem .local/state/mgem -type f ! -name 'fault*' ! -name '*.before' \
            -exec sha256sum {} + | sort)
    }
    before="$(own)"
    # The two have left theirs behind.
    rm -r $XDG_RUNTIME_DIR/hypr $XDG_RUNTIME_DIR/wayland-1*
    WAYLAND_DISPLAY=wayland-0 mgem-session > /tmp/session-third.log 2>&1 & session=$!
    for _ in $(seq 60); do [ ! -S $XDG_RUNTIME_DIR/wayland-1 ] || break; sleep 0.2; done
    export WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE="$(ls -t $XDG_RUNTIME_DIR/hypr | head -n 1)"
    for _ in $(seq 60); do [ -z "$(titles 2> /dev/null)" ] || break; sleep 0.3; done
    for _ in $(seq 30); do [ "$(hyprctl layers | grep -c mgem-bar)" = 0 ] || break; sleep 0.3; done
    sleep 1.5
    check "the third stays, and says why" "$(titles)" "Control Panel/Usual settings/"
    check "with the usual look and the menu bar" \
        "$(hyprctl getoption -j general:gaps_out | grep -c '10 10 10 10') $(hyprctl layers | grep -c mgem-bar)" "1 1"
    picture start
    export XDG_CURRENT_DESKTOP=MGEM:Hyprland MGEM_USUAL="$(ls -d $XDG_RUNTIME_DIR/mgem-usual.*)"
    mgem dark; sleep 0.5
    mgem reload; sleep 1.5
    plain="$(grep -lzxs MGEM_SHELL_PLAIN=1 /proc/[0-9]*/environ)"
    check "a change and a reload leave it so" "$(hyprctl layers | grep -c mgem-bar) ${plain:+plain}" "1 plain"
    mgem-text "$MGEM_USUAL/fault.txt" > /dev/null 2>&1 & sleep 2.5; picture fault
    check "what is known of the fault can be read" "$(grep -cE 'It had run for|hyprland.lua$' "$MGEM_USUAL/fault.txt")" 2
    check "the person's own files are as they were" \
        "$(own)" "$before"
    mgem reset all --yes > /dev/null
    check "and are moved away when that is asked for" \
        "$(ls $config | wc -l) $(cat $state/reset/*/settings.json)" '0 {"theme":"night","gap":30}'
    hyprctl dispatch 'hl.dsp.exit()' > /dev/null
    wait $session
    check "it ends as any other, and leaves nothing" "$(ls $state $XDG_RUNTIME_DIR | grep -cE '^faults|usual|leaves')" 0
    unset MGEM_USUAL MGEM_SHELL_PLAIN HYPRLAND_INSTANCE_SIGNATURE
    mkdir -p $config; rm -rf $XDG_RUNTIME_DIR/hypr $XDG_RUNTIME_DIR/wayland-1*
    echo 'hl.timer(function() hl.dispatch(hl.dsp.exit()) end, { timeout = 3000, type = "oneshot" })' > $config/hyprland.lua
    WAYLAND_DISPLAY=wayland-0 timeout 30 mgem-session > /tmp/session-fourth.log 2>&1
    check "who logs out by a key or program of their own makes no fault" "$(ls $state | grep -c '^faults$')" 0 ;;
screens)
    unset HYPRLAND_INSTANCE_SIGNATURE
    # Starts a session with this in one's own file, and tells its screens and the menu bars on them.
    begin() {
        export HOME=/tmp/person-$1 XDG_RUNTIME_DIR=/tmp/person-$1-run
        mkdir -p $HOME/.config/mgem; mkdir -m 700 $XDG_RUNTIME_DIR; ln -s /run/user/dev/wayland-0 $XDG_RUNTIME_DIR/wayland-0
        echo "$2" > $HOME/.config/mgem/hyprland.lua
        WAYLAND_DISPLAY=wayland-0 mgem-session > /tmp/session-$1.log 2>&1 & session=$!
        for _ in $(seq 60); do [ ! -S $XDG_RUNTIME_DIR/wayland-1 ] || break; sleep 0.2; done
        export HYPRLAND_INSTANCE_SIGNATURE="$(ls -t $XDG_RUNTIME_DIR/hypr | head -n 1)"
        for _ in $(seq 40); do [ "$(hyprctl layers | grep -c mgem-bar)" = 0 ] || break; sleep 0.3; done
        sleep 2; lit
    }
    lit() { echo "$(hyprctl -j monitors | jq -r '[.[].name] | sort | join(" ")'), $(hyprctl layers | grep -c mgem-bar)"; }
    begin all 'hl.monitor({ output = "", disabled = true })' > /tmp/lit
    check "with every screen switched off one stays on" "$(cat /tmp/lit)" "WAYLAND-1, 1"
    kill $session; wait $session
    begin one 'hl.monitor({ output = "WAYLAND-1", disabled = true })' > /tmp/lit
    check "so does the only one, switched off by its name" "$(cat /tmp/lit)" "WAYLAND-1, 1"
    hyprctl output create headless OTHER > /dev/null; sleep 1; hyprctl reload > /dev/null; sleep 1.5
    check "it goes off when there is another" "$(lit)" "OTHER, 1"
    hyprctl output remove OTHER > /dev/null; sleep 1.5
    check "and comes on when that is gone" "$(lit)" "WAYLAND-1, 1"
    kill $session; wait $session ;;
*) echo "reset.sh key|console|damaged|start|screens" >&2; exit 2 ;;
esac
exit "$failed"
