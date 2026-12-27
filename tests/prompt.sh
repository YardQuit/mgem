#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the password prompt in a real MGEM session, with a polkit that does not exist.
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
#   prompt.sh          questions, answers and refusals
#   prompt.sh menu     a menu that is open when the question comes
#   prompt.sh screens  an applet on another screen that wants the keyboard
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This is for the container, which has no polkit." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
shown() { hyprctl -j layers | grep -c '"namespace": "mgem-password"'; }
ask() { echo "$1" > "$state/ask"; sleep 1.2; }

[ "${1:-}" != screens ] || export MGEM_APPLETS=/mgem/tests/applets
. /mgem/tests/made_up_system.sh
check "it reports to polkit" "$(told registered)" registered

if [ "${1:-}" = menu ]; then
    point 90 14; click; sleep 0.4
    ask "Set the clock"
    # "Start a program" was here.
    point 110 42; click; sleep 0.5
    mgem launch; sleep 0.5
    check "nothing opens over the question" "$(hyprctl -j layers | grep -c '"namespace": "mgem-launcher"')" 0
    type "open sesame" -k Return
    check "and it gets the password" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock"
    exit "$failed"
fi

if [ "${1:-}" = screens ]; then
    hyprctl output create headless SECOND > /dev/null; sleep 2
    go() { hyprctl dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })" > /dev/null; sleep 0.4; }
    read -r left width < <(hyprctl -j monitors | jq -r '.[] | select(.name == "SECOND") | "\(.x) \(.width)"')
    read -r x _ < <(/mgem/tests/applets/where.sh "$left" "$width")
    go "$x" 14; click right; sleep 0.5
    type "a"
    check "the applet has the keyboard" "$(paste -sd '' /tmp/probed)" a
    go 600 400
    ask "Set the clock"
    type "open"
    go $((left + 300)) 300; go $((left + 320)) 320
    type " sesame" -k Return
    check "the password goes to the prompt, wherever the pointer is" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock"
    check "and nothing of it to the applet" "$(paste -sd '' /tmp/probed)" a
    exit "$failed"
fi

hyprctl eval "hl.dispatch(hl.dsp.exec_cmd('kitty sh -c \"cat > /tmp/typed\"'))" > /dev/null
sleep 1
me="$(id -un)"
ask "Set the clock"
check "a question is shown" "$(shown)" 1
grim /mgem/.project/tools/check/tmp-prompt.png 2> /dev/null
type "wrong" -k Return; sleep 0.5
check "a wrong password is passed on" "$(told "check\|wrong" | cut -d, -f1,2)" "check $me cookie-Set t,wrong"
sleep 0.7
check "and asked for again" "$(shown)" 1
grim /mgem/.project/tools/check/tmp-prompt-wrong.png 2> /dev/null
type "open sesame" -k Return
check "the right one allows it" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock"
sleep 0.3
check "and the question is gone" "$(shown)" 0

ask "Format a disk"
type "abc" -k Escape
told refused | grep -q 'refused Format a disk'
check "Escape refuses" "$? $(shown)" "0 0"
type "after" -k Return -M ctrl -k d -m ctrl; sleep 0.3
check "the window behind got only what came after" "$(cat /tmp/typed)" after

ask "First thing"
type "open ses"
rm -f "$state/told"
ask "Second thing"
check "a second request is refused" "$(told refused | grep -c "refused Second") $(shown)" "1 1"
type "ame" -k Return
check "and the first is still the one answered" "$(told done)" "right,done First thing"
sleep 0.3
ask "Fourth thing"
ask "Fifth thing"
type "wrong" -k Return; sleep 1
check "after a refusal the first has one try" "$(shown)" 0
rm -f "$state/told"
ask "Third thing"
check "after that the next one is shown" "$(shown)" 1
type -k Return
check "with nothing typed in it" "$(told "check\|wrong\|right" | grep -c right) $(shown)" "0 1"
type -k Escape
[ "$failed" = 0 ] || cat "$state/shell.log" "$state/polkit.log" "$state/bus.log"
exit "$failed"
