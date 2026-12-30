#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the password prompt in a real MGEM session, with a polkit that does not exist.
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
#   prompt.sh          questions, answers and refusals
#   prompt.sh menu     a menu that is open when the question comes
#   prompt.sh finger   a finger or the password, whichever comes first
#   prompt.sh taken    a reader that is taken, wrong fingers, an agent that hangs
#   prompt.sh locked   the screen is locked while something is asked
#   prompt.sh black    it is black, since the screen is to be locked and is not yet
#   prompt.sh screens  an applet on another screen that wants the keyboard
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This is for the container, which has no polkit." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
me="$(id -un)"
shown() { hyprctl -j layers | grep -c '"namespace": "mgem-password"'; }
ask() { echo "$1" > "$state/ask"; sleep 1.2; }

if [ "${1:-}" = black ]; then
    export MGEM_MINUTE=1 PATH="/tmp/black:$PATH"
    mkdir /tmp/black
    # A lock that fails while there is this file.
    printf '#!/bin/sh\n[ ! -e /tmp/black/fails ] || exit 1\nexec /mgem/bin/mgem-lock "$@"\n' > /tmp/black/mgem-lock
    chmod +x /tmp/black/mgem-lock
    touch /tmp/black/fails
fi
[ "${1:-}" != screens ] || export MGEM_APPLETS=/mgem/tests/applets
. /mgem/tests/made_up_system.sh
check "it reports to polkit" "$(told registered)" registered

if [ "${1:-}" = menu ]; then
    point 30 14; click; sleep 0.4
    ask "Set the clock"
    # "Start a program" was here.
    point 60 81; click; sleep 0.5
    mgem launch; sleep 0.5
    check "nothing opens over the question" "$(hyprctl -j layers | grep -c '"namespace": "mgem-launcher"')" 0
    type "open sesame" -k Return
    check "and it gets the password" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock"
    exit "$failed"
fi

touch_reader() { echo "$1" > "$state/new"; mv "$state/new" "$state/touch"; sleep 0.6; }
if [ "${1:-}" = finger ]; then
    touch "$state/has-reader"; sleep 0.3
    ask "Set the clock"
    grim /mgem/.project/tools/check/tmp-prompt-finger.png 2> /dev/null
    check "one check is begun" "$(told check | grep -o check | wc -l)" 1
    touch_reader right
    check "a finger allows it" "$(told done) $(shown)" "finger,done Set the clock 0"

    # Right after an answer no finger is taken for a while.
    ask "Read a disk"; sleep 1.2
    type "wrong" -k Return; sleep 0.5
    check "a wrong password leaves the question" "$(told wrong | sed 's/.*,//') $(shown)" "wrong 1"
    touch_reader wrong
    grim /mgem/.project/tools/check/tmp-prompt-finger-wrong.png 2> /dev/null
    check "so does a wrong finger" "$(shown)" 1
    touch_reader right
    check "and the finger still allows it" "$(told done) $(shown)" "finger,done Read a disk 0"

    ask "Add a user"; sleep 1.2
    type "open sesame" -k Return
    check "the password allows it while the reader waits" "$(told done | sed 's/.*,right/right/') $(shown)" "right,done Add a user 0"
    exit "$failed"
fi

agents() {
    for process in /proc/[0-9]*; do
        case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in *python3*Shell/agent.py*) echo "${process#/proc/}" ;; esac
    done
}
if [ "${1:-}" = taken ]; then
    touch "$state/has-reader"; sleep 0.3
    ask "Add a user"
    type "open sesame" -k Return
    told done > /dev/null
    # The check that was left still has the reader.
    ask "Turn it off"
    type "open sesame" -k Return
    check "with the reader taken the password is enough" "$(told done | sed 's/.*,right/right/') $(shown)" "right,done Turn it off 0"
    touch_reader right; rm -f "$state/told"

    ask "Open a port"; sleep 1.5
    for _ in 1 2 3; do touch_reader wrong; done
    type "open sesame" -k Return
    check "after three wrong fingers the password does it, in the same check" \
        "$(told done | sed "s/ $me / /")" "check cookie-Open,right,done Open a port"
    ask "Read a disk"
    kill -STOP "$(agents)"
    type -k Escape; sleep 2.2
    check "a prompt whose agent hangs can be left" "$(shown)" 0
    exit "$failed"
fi

if [ "${1:-}" = locked ]; then
    touch "$state/has-reader"; sleep 0.3
    ask "Set the clock"
    mgem-lock wait; sleep 1
    check "what was asked is refused when the screen locks" "$(told refused | sed 's/.*,//')" "refused Set the clock"
    touch_reader right
    check "a finger then allows nothing" "$(told finger | grep -c done)" 0
    ask "Read a disk"
    check "what comes meanwhile is not shown or checked" "$(shown) $([ -e "$state/told" ] && cat "$state/told")" "0 "
    type "open sesame" -k Return; sleep 2
    sleep 1
    check "but after it is unlocked" "$(hyprctl -j locked | jq -r .locked) $(shown)" "false 1"
    touch_reader right
    check "and can be answered" "$(told done | sed 's/.*finger/finger/')" "finger,done Read a disk"
    exit "$failed"
fi

if [ "${1:-}" = black ]; then
    set_to() { echo "{ \"mainsDim\": 0, \"mainsOff\": 0, \"lockAfter\": $1 }" > ~/.config/mgem/settings.json; }
    covers() { hyprctl -j layers | grep -c '"namespace": "mgem-dim"'; }
    ask "Set the clock"
    set_to 1; sleep 2.5
    check "what was asked is refused when it gets black" "$(told refused | sed 's/.*,//') $(covers)" "refused Set the clock 1"
    set_to 0
    ask "Read a disk"
    check "what comes then is not shown over the black" "$(shown) $(covers)" "0 1"
    type "open sesame" -k Return
    check "nor answered" "$([ -e "$state/told" ] && cat "$state/told")" ""
    rm /tmp/black/fails; sleep 5
    type "open sesame" -k Return; sleep 2.5
    check "but shown after the unlock" "$(hyprctl -j locked | jq -r .locked) $(covers) $(shown)" "false 0 1"
    type "open sesame" -k Return
    check "and answered" "$(told done | sed 's/.*,right/right/')" "right,done Read a disk"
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
ask "Set the clock"
check "a question is shown" "$(shown)" 1
grim /mgem/.project/tools/check/tmp-prompt.png 2> /dev/null
type "wrong" -k Return; sleep 0.5
check "a wrong password is passed on" "$(told wrong | cut -d, -f1,2)" "check $me cookie-Set t,wrong"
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
check "a second request waits" "$(shown) $([ -e "$state/told" ] && cat "$state/told")" "1 "
type "ame" -k Return
check "and the first is still the one answered" "$(told done | sed 's/.*,right/right/')" "right,done First thing"
sleep 0.8
check "then the second is shown" "$(shown)" 1
type "wrong" -k Return; sleep 0.5
type "open sesame" -k Return
check "and answered, also after a wrong password" "$(told done | sed 's/.*,right/right/') $(shown)" "right,done Second thing 0"
kill "$(agents)"
sleep 2
check "an agent that ends is started again" "$(told registered)" registered
ask "Third thing"
check "and asks again" "$(shown)" 1
type -k Return
check "with nothing typed in it" "$(told "check\|wrong\|right" | grep -c right) $(shown)" "0 1"
type -k Escape
[ "$failed" = 0 ] || cat "$state/shell.log" "$state/polkit.log" "$state/bus.log"
exit "$failed"
