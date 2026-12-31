#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the lock screen in a real MGEM session, with the container's own account and PAM:
#   lock.sh password   what unlocks and what does not
#   lock.sh face       the picture of the account, and a strange file in its place
#   lock.sh crash      what happens when the lock screen goes away
#   lock.sh hangs      a lock screen that is in the way of the next
#   lock.sh refused    odd passwords, and a crash in the middle of a check
#   lock.sh keyboard   the last keyboard goes and comes back, as on the way to a text console
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
locked="$XDG_RUNTIME_DIR/mgem-locked"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Asks Hyprland, not the lock screen.
is_locked() { hyprctl -j locked | jq -r .locked; }
screens() { # how many lock screens run; with an argument, sends them a signal
    local count=0 process
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' < "$process/cmdline" 2> /dev/null | grep -q '^[^ ]*quickshell .*apps/lock.qml'; then
            count=$((count + 1))
            [ $# = 0 ] || kill "$1" "${process#/proc/}"
        fi
    done
    echo "$count"
}
answer() { type "$1" -k Return; sleep "$2"; }
# The keyboard that "dev session" holds is the last one.
unplug() {
    local process
    for process in /proc/[0-9]*; do
        [ "$(cat "$process/comm" 2> /dev/null)" = wtype ] && kill "${process#/proc/}"
    done
    sleep 0.3
}
plug() { wtype -s 3600000 -k F24 & sleep "$1"; }
# The number of the lock screen, and what mgem-lock has told it.
number() { cat "$XDG_RUNTIME_DIR/mgem-lock.guard"; }
mentioned() { tr '\0' '\n' < "/proc/$(number)/environ" | grep '^MGEM_LOCK' | xargs; }
keyboards() { hyprctl -j devices | jq '.keyboards | length'; }

[ "$1" != face ] || . "$(dirname "${BASH_SOURCE[0]}")/own_face.sh"
hyprctl eval "hl.dispatch(hl.dsp.exec_cmd('kitty --override allow_remote_control=no sh -c \"cat > /tmp/typed\"'))" > /dev/null
sleep 1
check "at first it is open" "$(is_locked)" false
mgem-lock wait
check "the wait ends when it is locked" "$? $(is_locked) $([ -e "$locked" ] && echo sign)" "0 true sign"
sleep 0.5

case "$1" in
face)
    look() { sleep 1; grim "/mgem/.project/tools/check/tmp-lock-$1.png"; own_face "/mgem/.project/tools/check/tmp-lock-$1.png"; }
    check "the picture is there" "$(look face)" yes
    answer "open sesame" 1.5
    check "it is unlocked" "$(is_locked)" false
    keep-face /usr/bin/bash dev
    mgem-lock wait
    check "a strange file is left out" "$(is_locked) $(look letters)" "true no"
    answer "open sesame" 1.5
    check "and keeps nobody out" "$(is_locked)" false ;;
password)
    grim /mgem/.project/tools/check/tmp-lock.png 2> /dev/null
    mgem-lock
    check "a second one does not start" "$? $(screens)" "0 1"
    answer "" 0.5
    check "Return alone asks for nothing" "$(is_locked)" true
    answer "wrong" 3
    check "a wrong password does not unlock" "$(is_locked)" true
    answer "open sesam" 3
    check "nor does a part of the right one" "$(is_locked)" true
    type "open sesame"
    for _ in {1..11}; do type -k BackSpace; done
    type -M ctrl -k z -m ctrl -k Return; sleep 3
    check "nor the right one that was typed and deleted, by Ctrl+Z" "$(is_locked)" true
    type "xx" -k Escape
    answer "open sesame" 1.5
    check "the right one does, and Escape clears the box" "$(is_locked) $(screens)" "false 0"
    check "the sign is gone" "$([ -e "$locked" ] && echo there)" ""
    type "after" -k Return -M ctrl -k d -m ctrl; sleep 0.3
    check "the window behind got nothing of it" "$(cat /tmp/typed)" after
    hyprctl eval 'hl.config({ input = { resolve_binds_by_sym = true } })' > /dev/null
    type -M logo -k Escape -m logo; sleep 1.5
    check "a key locks" "$(is_locked)" true
    answer "open sesame" 1.5
    check "and it opens again" "$(is_locked)" false ;;
crash)
    for signal in -SEGV -KILL -TERM; do
        screens "$signal" > /dev/null; sleep 0.2
        check "it stays locked after $signal" "$(is_locked)" true
        sleep 2.3
        check "and there is a new lock screen" "$(is_locked) $(screens)" "true 1"
    done
    for process in /proc/[0-9]*; do
        [ "$(cat "$process/comm" 2> /dev/null)" = mgem-lock ] && kill -KILL "${process#/proc/}"
    done
    screens -KILL > /dev/null; sleep 1
    check "without the script it stays locked" "$(is_locked) $(screens)" "true 0"
    mgem-lock wait
    check "and can be brought back" "$? $(screens)" "0 1"
    answer "open sesame" 1.5
    check "to unlock" "$(is_locked)" false
    good=0
    for _ in 1 2 3; do
        echo locked > "$locked"
        mgem-lock wait && [ "$(is_locked) $(screens)" = "true 1" ] && good=$((good + 1))
        sleep 0.3
        answer "open sesame" 1
    done
    check "a sign left behind is not taken for a lock" "$good" 3 ;;
hangs)
    answer "open sesame" 1.5
    # A lock screen that no longer hides anything, but has not ended.
    (exec -a quickshell bash -c 'echo $$ > "$1"; exec 9>> "$1"; flock 9; exec quickshell --path /mgem/tests/visual/controls.qml' \
        sh "$XDG_RUNTIME_DIR/mgem-lock.guard") > /dev/null 2>&1 &
    sleep 1
    mgem-lock wait 8
    check "one that is slow to start is left alone" "$?" 1
    : > "$locked"
    mgem-lock wait 10
    check "one that hangs is put aside" "$? $(is_locked)" "0 true"
    answer "open sesame" 1.5 ;;
refused)
    answer "" 0.2; answer "" 3
    check "an empty password does not unlock" "$(is_locked)" true
    type "$(printf 'a%.0s' $(seq 600))" -k Return; sleep 3
    check "nor a very long one" "$(is_locked) $(screens)" "true 1"
    type "wrong" -k Return
    screens -KILL > /dev/null; sleep 2.5
    check "nor a crash in the middle of a check" "$(is_locked) $(screens)" "true 1"
    answer "open sesame" 1.5
    check "the right one still does" "$(is_locked)" false ;;
keyboard)
    type "open ses"
    first="$(number)"
    top() { grim -t ppm -g "600,4 1x1" - 2> /dev/null | tail -c 3 | od -An -tx1 | tr -d ' '; }
    (while [ ! -e /tmp/enough ]; do
        top >> /tmp/seen; hyprctl -j locked >> /tmp/states
    done) &
    unplug
    check "there is no keyboard" "$(keyboards) $(is_locked)" "0 true"
    sleep 3
    check "a new lock screen is there before the keyboard" \
        "$([ "$(number)" != "$first" ] && echo new) $(is_locked) $(screens)" "new true 1"
    check "and is not taken for one after a crash" "$(mentioned)" MGEM_LOCK_FINGERS=0
    second="$(number)"
    sleep 2
    check "and it stays while there is none" "$(number)" "$second"
    plug 1
    answer "ame" 3
    check "what was typed before counts no more" "$(is_locked)" true
    touch /tmp/enough; sleep 0.3
    check "it was locked all the time" "$(grep -c '"locked": *false' /tmp/states)" 0
    answer "open sesame" 1.5
    check "the password opens with the keyboard that came back" "$(is_locked)" false
    # The menu bar is there now, in its own colour.
    check "and nothing of the session was seen before" "$([ "$(wc -l < /tmp/seen)" -gt 20 ] && grep -c "$(top)" /tmp/seen)" 0
    check "the window behind got nothing of it" "$(cat /tmp/typed)" ""
    # As on the way to a text console and back at once, and locked while there is none.
    mgem-lock wait; sleep 1
    unplug; plug 0; sleep 3
    answer "open sesame" 1.5
    check "nor does a short moment without one matter" "$(is_locked)" false
    unplug; mgem-lock wait; sleep 1; plug 1
    answer "open sesame" 1.5
    check "nor a lock that begins without one" "$(is_locked) $(cat /tmp/typed)" "false "
    # Hyprland, which can be made not to say whether it is locked.
    mkdir /tmp/quiet
    printf '#!/bin/sh\n[ -e /tmp/quiet/on ] && [ "$2" = locked ] && exit 1\nexec %s "$@"\n' "$(command -v hyprctl)" > /tmp/quiet/hyprctl
    chmod +x /tmp/quiet/hyprctl
    PATH="/tmp/quiet:$PATH" MGEM_LOCK_FINGERS=-5 MGEM_LOCK_PLAIN=1 mgem-lock wait; sleep 1
    check "what the session has set is not told" "$(mentioned)" ""
    first="$(number)"
    type "wrong" -k Return; unplug; sleep 0.5
    check "a check under way is waited for" "$(number)" "$first"
    touch /tmp/quiet/on; sleep 3.5; rm /tmp/quiet/on
    check "and then a new one comes" "$([ "$(number)" != "$first" ] && echo new) $(is_locked)" "new true"
    check "without the session in between, also when Hyprland did not answer" \
        "$(hyprctl -j getoption misc:lockdead_screen_delay | jq -r .int)" 0
    plug 1; answer "open sesame" 1.5
    check "and the password opens it" "$(is_locked)" false ;;
esac
exit "$failed"
