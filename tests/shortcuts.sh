#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the keyboard shortcuts and their window in a real MGEM session:
#   shortcuts.sh change    other keys for a shortcut, and keys that are taken
#   shortcuts.sh stop      ways to leave the change of one
#   shortcuts.sh add       a shortcut for a command
#   shortcuts.sh program   and one for a program
#   shortcuts.sh letters   the letters beside the arrows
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
main() { at 440 501; }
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
    at 285 501; sleep 0.8
    check "Usual gives the usual ones back" "$(bound files) $(jq -c .keys $saved)" '64 F {"close":""}'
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
    echo '{ "own": [{ "keys": "SUPER + J", "command": "one" }, { "keys": "SUPER + K", "command": "two" }] }' > $saved; sleep 0.8
    choose "one"; main; echo '{ "own": [{ "keys": "SUPER + K", "command": "two" }] }' > $saved; sleep 0.5
    type -k F6; sleep 0.8; picture shortcuts-elsewhere
    check "nor to another that is in its place now" "$(jq -c .own $saved)" '[{"keys":"SUPER + K","command":"two"}]'
    type -k Escape; type -M ctrl w -m ctrl; sleep 0.6
    check "the window can be closed by its key" "$(windows)" "" ;;
add)
    open
    choose "add a shortcut"; type -k Escape; sleep 0.3
    check "Escape goes back and not away" "$(windows)" mgem-shortcuts
    choose "add a shortcut"; type -M ctrl f -m ctrl; type "a command" -k Return -k Return; sleep 0.4
    type 'echo "it worked" > /tmp/worked' -k Return; sleep 0.4
    type -M logo -M shift -k y -m shift -m logo; sleep 0.8; picture shortcuts-own
    check "a command is kept" "$(jq -c '.own[]' $saved)" '{"keys":"SUPER + SHIFT + Y","command":"echo \"it worked\" > /tmp/worked"}'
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
    at 285 501; sleep 0.8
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
files)
    check "both lists of the usual keys are the same" "$(hyprctl eval "
        local usual, made = dofile('/usr/share/mgem/hypr/keys.lua').usual, dofile('$HOME/.local/state/mgem/hyprland-keys.lua').keys
        for name, keys in pairs(usual) do if made[name] ~= keys then error(name) end end
        for name in pairs(made) do if not usual[name] then error(name) end end")" ok
    echo '{ "keys": { "files": "super+p", "control": 5 } }' > $saved; sleep 1
    check "a file changed by hand is followed" "$(bound files) $(bound control)" "64 P 64 C"
    point 88 14; click; sleep 0.5; picture shortcuts-menu; type -k Escape
    echo '{ "keys": { "files": "SUPER + P", "lock": "SUPER + nonsense" } }' > $saved; sleep 1
    check "a key that is unknown leaves the others" "$(bound lock) $(bound leave)" " 65 E"
    echo '{ "keys": ' > $saved; sleep 1
    check "a file with a mistake changes nothing" "$(bound files)" "64 P"
    open; choose "file window"; at 370 501; sleep 0.6; picture shortcuts-broken
    check "and is not written over" "$(cat $saved)" '{ "keys": '
    type -M ctrl w -m ctrl; sleep 0.5
    echo '{}' > $saved
    echo 'hl.bind("SUPER + J", hl.dsp.exec_cmd("true"), { description = "Mine" })' >> ~/.config/mgem/hyprland.lua; hyprctl reload > /dev/null; sleep 0.8
    open; choose "mine"; picture shortcuts-mine
    choose "file window"; main; super j; picture shortcuts-stays
    check "a key of one's own config is not given away" "$(bound files)" "64 F" ;;
esac
check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/shortcuts.log | grep -vE 'locale|textinput')" ""
exit "$failed"
