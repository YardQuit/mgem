#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the keyboard shortcuts and their window in a real MGEM session:
#   shortcuts.sh change    other keys for a shortcut, and keys that are taken
#   shortcuts.sh stop      ways to leave the change of one
#   shortcuts.sh add       a shortcut for a command
#   shortcuts.sh program   and one for a program
#   shortcuts.sh letters   the letters beside the arrows
#   shortcuts.sh several   a second key for a shortcut, and one deleted, then and after a new start
#   shortcuts.sh older     files from before a shortcut had a list of keys
#   shortcuts.sh dark      the one for light and dark mode, held down and beside an open Control Panel
#   shortcuts.sh files     what is written in the files by hand
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes shortcuts, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
saved=~/.config/mgem/shortcuts.json
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
picture() { grim "/mgem/.project/tools/check/tmp-$1.png" 2> /dev/null; }
# The keys that Hyprland has for a shortcut, as modifiers and key.
bound() { hyprctl -j binds | jq -r --arg name "mgem: $1" '.[] | select(.description == $name) | "\(.modmask) \(.key)"' | sort | paste -sd,; }
windows() { hyprctl -j clients | jq -r '.[].class' | sort | paste -sd,; }
super() { type -M logo -k "$1" -m logo; sleep 0.6; }
open() {
    mgem-shortcuts > /tmp/shortcuts.log 2>&1 & sleep 2.2
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-shortcuts") | .at | join(" ")')
}
at() { point $((x + $1)) $((y + $2)); click; sleep 0.3; }
# The button at the right: "Change..." or "Use it here".
main() { at 544 501; }
# Finds a shortcut by its words and chooses it.
choose() { type -M ctrl f -m ctrl; type -M ctrl a -m ctrl; type "$1" -k Return -k Return; sleep 0.3; }

case "$1" in
change)
    open
    choose "file window"; main
    super q
    check "keys that are taken do nothing while they are pressed" "$(windows)" mgem-shortcuts
    picture shortcuts-taken
    check "and are not given away unasked" "$(bound files) $(bound close)" "64 F 64 Q"
    main; sleep 0.8
    check "but may be" "$(bound files) $(bound close)" "64 Q "
    super q; sleep 1.5
    check "they do the new thing at once" "$(windows)" mgem-files,mgem-shortcuts
    super f; sleep 1
    check "and the old ones nothing" "$(windows)" mgem-files,mgem-shortcuts
    point $((x + 250)) $((y + 14)); click
    at 163 501; sleep 0.8
    check "\"Usual keys\" gives the usual ones back" "$(bound files) $(jq -c .keys $saved)" '64 F {"close":[]}'
    main; type e; sleep 0.3; picture shortcuts-typing
    check "a letter alone is not taken" "$(bound files)" "64 F"
    type -k Escape; sleep 0.3; super c; sleep 1
    check "after Escape the keys work as before" "$(windows)" mgem-control,mgem-files,mgem-shortcuts ;;
stop)
    open
    choose "file window"; main; type -k Escape; type -k F5; sleep 0.4; type -k F5; sleep 0.4
    check "after Escape no keys are taken" "$(bound files)" "64 F"
    main; super q; type -M ctrl f -m ctrl; type "zzz"; sleep 0.3; main; sleep 0.8
    check "nothing is given to one that is hidden" "$(bound files) $(bound close)" "64 F 64 Q"
    echo '{ "own": [{ "keys": "SUPER + J", "command": "alpha" }, { "keys": "SUPER + K", "command": "beta" }] }' > $saved; sleep 0.8
    other='{ "own": [{ "keys": "SUPER + K", "command": "beta" }] }'
    choose "alpha"; main; echo "$other" > $saved; sleep 0.5
    type -k F6; sleep 0.8; picture shortcuts-elsewhere
    check "nor to another that is in its place now" "$(cat $saved)" "$other"
    type -k Escape; type -M ctrl w -m ctrl; sleep 0.6
    check "the window can be closed by its key" "$(windows)" "" ;;
add)
    open
    choose "add a shortcut"; type -k Escape; sleep 0.3
    check "Escape goes back and not away" "$(windows)" mgem-shortcuts
    choose "add a shortcut"; type -M ctrl f -m ctrl; type "a command" -k Return -k Return; sleep 0.4
    type 'echo "it worked" > /tmp/worked' -k Return; sleep 0.4
    type -M logo -M shift -k y -m shift -m logo; sleep 0.8; picture shortcuts-own
    check "a command is kept" "$(jq -c '.own[]' $saved)" '{"keys":["SUPER + SHIFT + Y"],"command":"echo \"it worked\" > /tmp/worked"}'
    type -M logo -M shift -k y -m shift -m logo; sleep 0.5
    check "and run by its keys" "$(cat /tmp/worked)" "it worked" ;;
program)
    open
    choose "add a shortcut"; type -M ctrl f -m ctrl; type "control panel"; sleep 0.3; picture shortcuts-choose; type -k Return -k Return; sleep 0.4
    super p; sleep 0.4; picture shortcuts-program
    check "a program is kept by its name" "$(jq -r '.own[0].command' $saved)" "mgem launch mgem-control"
    super p; sleep 1.5
    check "and started" "$(windows)" mgem-control,mgem-shortcuts
    super q
    at 143 501; sleep 0.8
    check "one can be removed" "$(jq -c .own $saved) $(bound own)" "[] " ;;
letters)
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ workspace = 3 }))' > /dev/null
    kitty --title One > /dev/null 2>&1 & sleep 1.2
    kitty --title Two > /dev/null 2>&1 & sleep 1.2
    at_left() { hyprctl -j clients | jq -r 'min_by(.at[0]).title'; }
    active() { hyprctl -j activewindow | jq -r .title; }
    wide() { hyprctl -j activewindow | jq '.size[0]'; }
    left=$(at_left); right=$([ "$left" = One ] && echo Two || echo One)
    # From the edge Hyprland goes round to the other side.
    hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'title:^$right\$' }))" > /dev/null; sleep 0.3
    super h; check "H goes to the window on the left" "$(active)" "$left"
    super l; check "L to the one on the right" "$(active)" "$right"
    before=$(wide); type -M logo -M ctrl -k h -m ctrl -m logo; sleep 0.5
    check "with Ctrl it changes the size" "$([ "$(wide)" != "$before" ] && echo yes)" yes
    type -M logo -M shift -k h -m shift -m logo; sleep 0.5
    check "with Shift the window moves" "$(at_left)" "$right"
    super right; check "the arrows do what they did" "$(active)" "$left" ;;
several)
    open
    choose "file window"; at 417 501; super p; sleep 0.5
    check "a shortcut gets a second key" "$(bound files) $(jq -c .keys.files $saved)" '64 F,64 P ["SUPER + F","SUPER + P"]'
    picture shortcuts-several
    super p; sleep 1
    check "which works" "$(windows)" mgem-files,mgem-shortcuts
    super q; point $((x + 250)) $((y + 14)); click
    # The key that was added is marked; Left marks the first one.
    choose "file window"; type -k Left -k Delete; sleep 0.8
    check "the marked key is deleted" "$(bound files) $(jq -c .keys.files $saved)" '64 P ["SUPER + P"]'
    super f; sleep 1
    check "and does nothing any more" "$(windows)" mgem-shortcuts
    at 286 501; sleep 0.8
    check "the last one too" "$(bound files)$(jq -c .keys.files $saved)" '[]' ;;
login)
    echo '{ "keys": { "files": ["SUPER + P", "SUPER + Y"], "control": [] } }' > $saved; sleep 1
    # What a new login does: Hyprland reads the file made for it, and the shell is started.
    hyprctl reload > /dev/null; sleep 0.5; mgem-reload > /tmp/reload.log 2>&1; check "the shell starts again" "$?" 0; sleep 1
    check "after a new start the keys are still those" "$(bound files) $(bound control)" "64 P,64 Y "
    super f; super c; sleep 1
    check "the deleted ones do nothing" "$(windows)" ""
    super y; sleep 1.5
    check "and the added one works" "$(windows)" mgem-files ;;
older)
    echo '{ "keys": { "focus_left": "SUPER + F9", "focus_up": "", "focus_down_too": "" } }' > $saved; sleep 1
    check "a changed key leaves the letter" "$(bound focus_left)" "64 F9,64 H"
    check "and an emptied one the other" "$(bound focus_up) $(bound focus_down)" "64 K 64 down"
    # The file for Hyprland as it was made before there were lists, which is read until the shell has made another.
    cat > ~/.local/state/mgem/hyprland-keys.lua <<'LUA'
return { keys = { focus_left = "SUPER + F9", focus_left_too = "SUPER + H", focus_up = "SUPER + up", focus_up_too = "SUPER + up",
    focus_down = "", focus_down_too = "" }, own = {} }
LUA
    hyprctl reload > /dev/null; sleep 0.8
    check "the older file for Hyprland keeps both keys" "$(bound focus_left)" "64 F9,64 H"
    check "none twice and none that was taken away" "$(bound focus_up)/$(bound focus_down)" "64 up/"
    check "and what it says nothing of is usual" "$(bound focus_right)" "64 L,64 right"
    open; choose "usual keys for all"; main; sleep 0.8
    check "all get their usual keys again" "$(jq -c .keys $saved) $(bound focus_up)" '{} 64 K,64 up' ;;
dark)
    settings=~/.config/mgem/settings.json
    mode() { jq .dark "$settings"; }
    hold_down() { type -M logo -P d -s 1500 -p d -m logo; sleep 0.8; }
    check "Super+D is bound" "$(bound dark)" "64 D"
    super d; check "it makes the mode dark" "$(mode)" true
    super d; check "and light again" "$(mode)" false
    hold_down; check "held down it turns over once" "$(mode)" true
    point 140 14; click; sleep 0.4; picture shortcuts-dark-menu; type -k Escape
    super c; sleep 1.5; super d
    check "it turns over beside an open Control Panel" "$(windows) $(mode)" "mgem-control false"
    picture shortcuts-dark-panel
    type -k Escape; type -k Escape; sleep 0.8
    check "whose Cancel leaves that" "$(windows) $(mode)" " false"
    echo '{ "own": [{ "keys": "SUPER + D", "command": "touch /tmp/mine" }] }' > $saved; sleep 1
    super d; check "a Super+D of one's own stays that" "$(ls /tmp/mine) $(mode) $(bound dark)" "/tmp/mine false " ;;
files)
    check "both lists of the usual keys are the same" "$(hyprctl eval "
        local usual, made = dofile('/usr/share/mgem/hypr/keys.lua').usual, dofile('$HOME/.local/state/mgem/hyprland-keys.lua').lists
        for name, keys in pairs(usual) do if table.concat(made[name], ',') ~= table.concat(keys, ',') then error(name) end end
        for name in pairs(made) do if not usual[name] then error(name) end end")" ok
    echo '{ "keys": { "files": "super+p", "control": 5 } }' > $saved; sleep 1
    check "a file changed by hand is followed" "$(bound files) $(bound control)" "64 P 64 C"
    point 88 14; click; sleep 0.5; picture shortcuts-menu; type -k Escape
    echo '{ "keys": { "files": "SUPER + P", "lock": "SUPER + nonsense" } }' > $saved; sleep 1
    check "a key that is unknown leaves the others" "$(bound lock) $(bound leave)" " 65 E"
    echo '{ "keys": ' > $saved; sleep 1
    check "a file with a mistake changes nothing" "$(bound files)" "64 P"
    open; choose "file window"; at 286 501; sleep 0.6; picture shortcuts-broken
    check "and is not written over" "$(cat $saved)" '{ "keys": '
    type -M ctrl w -m ctrl; sleep 0.5
    echo '{}' > $saved
    echo 'hl.bind("SUPER + J", hl.dsp.exec_cmd("true"), { description = "Mine" })' >> ~/.config/mgem/hyprland.lua; hyprctl reload > /dev/null; sleep 0.8
    open; choose "mine"; picture shortcuts-mine
    choose "file window"; main; super j; picture shortcuts-stays
    check "a key of one's own config is not given away" "$(bound files)" "64 F" ;;
esac
touch /tmp/shortcuts.log
check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/shortcuts.log | grep -vE 'locale|textinput')" ""
exit "$failed"
