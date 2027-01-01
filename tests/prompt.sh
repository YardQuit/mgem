#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the password prompt in a real MGEM session, with a polkit that does not exist.
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
#   prompt.sh          questions, answers and refusals
#   prompt.sh menu     a menu that is open when the question comes
#   prompt.sh applet   an applet that opens windows by itself before and after the question
#   prompt.sh typing   keys that are pressed too early, held, or after the keyboard was lost
#   prompt.sh finger   a finger or the password, whichever comes first
#   prompt.sh taken    a reader that is taken, wrong fingers, an agent that hangs
#   prompt.sh locked   the screen is locked while something is asked
#   prompt.sh black    it is black, since the screen is to be locked and is not yet
#   prompt.sh screens  an applet on another screen that wants the keyboard
#   prompt.sh unplugged  the screen that the question is on goes away
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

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
# With it the shell sets the modes of the workspaces.
[ "${1:-}" != applet ] || export XDG_CURRENT_DESKTOP=MGEM:Hyprland
case "${1:-}" in screens | applet | unplugged | typing) export MGEM_APPLETS=/mgem/tests/applets ;; esac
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

screen="$(hyprctl -j monitors | jq -r '.[0].name')"
probe() { # what the applet is to open, screen
    quickshell ipc --path /usr/share/mgem/apps/shell.qml call "probe ${2:-$screen}" "$1" > /dev/null; sleep 0.7
}
# What was typed before the keyboard was lost can go on for so long.
rest() { sleep 2.2; }
unanswered() { echo "$([ -e "$state/told" ] && cat "$state/told") $(shown)"; }
if [ "${1:-}" = typing ]; then
    notice() { grim -g "430,408 420x40" - | md5sum; } # below the box, where the cursor blinks
    ask "Set the clock"
    plain="$(notice)"
    type "open ses"; probe over; sleep 0.2
    type "ame" -k Return
    check "the rest of a password is no answer, also after a pause" "$(unanswered)" " 1"
    rest; type "open sesame" -k Return
    check "the whole one is" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock"
    sleep 0.5; type -k Escape

    echo "Read a disk" > "$state/ask"; sleep 0.4
    wtype -P x -s 1600 -p x -s 100; sleep 0.7
    check "one key says nothing" "$([ "$(notice)" = "$plain" ] && echo empty)" empty
    type "open sesame" -k Return
    check "a key that is held from before is not typed" "$(told done | sed 's/.*,right/right/')" "right,done Read a disk"

    echo "Add a user" > "$state/ask"; sleep 0.35
    wtype -d 100 "open" -s 100; sleep 0.8
    grim /mgem/.project/tools/check/tmp-prompt-early.png 2> /dev/null
    check "several too early are told of" "$([ "$(notice)" = "$plain" ] || echo said)" said
    type "open sesame" -k Return
    check "and are no part of the answer" "$(told done | sed 's/.*,right/right/')" "right,done Add a user"

    ask "Open a port"
    probe slow; sleep 5
    layers() { hyprctl -j layers | jq -c '[.. | objects | select(.namespace? == "mgem-password") | .address]'; }
    before="$(layers)"
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do sleep 0.2; [ "$(layers)" = "$before" ] || before=another; done
    check "a window that takes the keyboard back after a second is not fought for ever either" "$before" "$(layers)"
    probe leave; rest
    type "open sesame" -k Return
    check "and the question is answered when it is gone" "$(told done | sed 's/.*,right/right/')" "right,done Open a port"
    exit "$failed"
fi
if [ "${1:-}" = applet ]; then
    probed() { cat /tmp/probed 2> /dev/null | paste -sd ''; rm -f /tmp/probed; }
    red() { grim -g "${1:-350,150} 1x1" -t ppm - | tail -c 3 | od -An -tu1 | xargs; }
    bars() { hyprctl -j layers | grep -c '"namespace": "mgem-bar"'; }
    printf '#!/bin/bash\ntrap "stty size >> /tmp/sizes" WINCH\nwhile :; do sleep 0.05; done\n' > /tmp/sized; chmod +x /tmp/sized
    check "windows are side by side" "$(mgem mode strip 2>&1)" ""; sleep 1
    hyprctl eval "hl.exec_cmd('kitty /tmp/sized')" > /dev/null; sleep 1.5
    rm -f /tmp/sizes
    layer() { hyprctl -j layers | jq -r --arg name "$1" '[.. | objects | select(.namespace? == $name) | .address] | join(" ")'; }
    read -r x _ < <(/mgem/tests/applets/where.sh 600 680)
    probe grab; type "a"
    check "an applet's menu has the keyboard" "$(probed) $(red 640,250)" "a 255 0 0"
    # A click elsewhere closes it.
    point 100 600; click
    point "$x" 14; click middle; point 100 600
    check "and its panel is open" "$(red)" "255 0 0"
    ask "Set the clock"
    check "the panel is not over the question, and the bar is away" "$([ "$(red)" = "255 0 0" ] || echo gone) $(bars)" "gone 0"
    type "open"
    probe grab
    type " sesame" -k Return
    check "a menu that opens after the question gets nothing" "$(probed)" ""
    check "and the password goes to the question" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock"
    sleep 0.5
    check "the bar and the panel are there again" "$(bars) $(shown) $(red)" "1 0 255 0 0"
    type "b"
    check "but not the menu, which would get what is typed next" "$(probed)" ""

    ask "Read a disk"
    # What is typed goes on while another window comes over the question.
    wtype -d 100 "open sesame" -k Return & sleep 0.5
    probe over; sleep 1
    grim /mgem/.project/tools/check/tmp-prompt-applet-over.png 2> /dev/null
    check "no part of a password is an answer when the keyboard was lost" "$(unanswered)" " 1"
    probed > /dev/null; rest
    type "open sesame" -k Return
    check "but the whole one is, typed anew" "$(told done | sed 's/.*,right/right/')" "right,done Read a disk"
    check "and the other window got nothing of that" "$(probed)" ""
    sleep 0.5; type -k Escape

    ask "Add a user"
    type "open"
    probe keep; sleep 0.8
    before="$(layer mgem-password)"
    for _ in 1 2 3 4 5; do sleep 0.2; [ "$(layer mgem-password)" = "$before" ] || before=another; done
    check "a window that takes the keyboard back each time is not fought for ever" "$before" "$(layer mgem-password)"
    grim /mgem/.project/tools/check/tmp-prompt-applet-keep.png 2> /dev/null
    type -k Return
    check "and nothing is answered" "$(unanswered)" " 1"
    probe leave; rest
    type "open sesame" -k Return
    check "until it is gone" "$(told done | sed 's/.*,right/right/')" "right,done Add a user"
    check "no window has changed its size meanwhile" "$(cat /tmp/sizes 2> /dev/null)" ""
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
        case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in */mgem-polkit-agent*) echo "${process#/proc/}" ;; esac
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

go() { hyprctl dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })" > /dev/null; sleep 0.4; }
where() { hyprctl -j layers | jq -r 'to_entries[] | select([.value | .. | objects | .namespace?] | index("mgem-password")) | .key'; }
if [ "${1:-}" = unplugged ]; then
    # Its screen goes, when the question is as it came and when it was put up anew.
    for raise in "" over; do
        [ -n "$(hyprctl -j monitors | jq -r '.[] | select(.name == "SECOND") | .name')" ] || { hyprctl output create headless SECOND > /dev/null; sleep 2; }
        left="$(hyprctl -j monitors | jq -r '.[] | select(.name == "SECOND") | .x')"
        go $((left + 300)) 300
        ask "Open a port"
        check "it is on the other screen" "$(where)" SECOND
        [ -z "$raise" ] || { probe over; }
        type "open"
        hyprctl output remove SECOND > /dev/null; rest
        check "it comes to the screen that is left${raise:+, also after it was put up anew}" "$(where) $(shown)" "$screen 1"
        type "open sesame" -k Return
        check "and is answered there" "$(told done | sed 's/.*,right/right/')" "right,done Open a port"
        sleep 0.5; type -k Escape
    done
    ask "Format a disk"
    hyprctl output remove "$screen" > /dev/null; sleep 1.5
    hyprctl output create headless THIRD > /dev/null; rest
    check "it is there when a screen comes after the only one went" "$(where)" THIRD
    type "open sesame" -k Return
    check "and can be answered" "$(told done | sed 's/.*,right/right/')" "right,done Format a disk"
    sleep 0.5; ask "Set the clock"
    check "and so can the next one" "$(shown)" 1
    exit "$failed"
fi

if [ "${1:-}" = screens ]; then
    hyprctl output create headless SECOND > /dev/null; sleep 2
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

    for over in "$screen" SECOND; do
        go 600 400
        ask "Read a disk"
        before="$(where)"
        go $((left + 300)) 300
        probe over "$over"
        go $((left + 320)) 320
        check "the question stays on its screen when a window opens on $over" "$(where)" "$before"
        rest
        type "open sesame" -k Return
        check "and gets the password" "$(told done | sed 's/.*,right/right/')" "right,done Read a disk"
        type -k Escape; sleep 0.8
        [ "$over" = "$screen" ] || continue
        go 600 400
        # The one from the beginning is still there.
        probe leave SECOND
        ask "Turn it off"; probe over SECOND
        check "the shade of the other screen is over a window that opens there" "$(hyprctl -j layers |
            jq -r '.SECOND.levels["3"] | map(.namespace) | last')" mgem-password-cover
        type -k Escape; told refused > /dev/null; sleep 0.5; type -k Escape
    done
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

above() { grim -g "500,0 280x8" - | md5sum; }
ask "Set the clock"; plain="$(above)"; type -k Escape; told refused > /dev/null
ask "$(printf 'word %.0s' {1..3000})"
grim /mgem/.project/tools/check/tmp-prompt-long.png 2> /dev/null
check "the longest question stays within the screen" "$(above)" "$plain"
type "open sesame" -k Return
check "and is answered like others" "$(told done | sed 's/.*,right/right/' | cut -c 1-20)" "right,done word word"
sleep 0.5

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
