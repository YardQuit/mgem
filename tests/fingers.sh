#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks fingerprints in a real MGEM session, with fprintd, its PAM module and a reader that
# libfprint makes up:
#   fingers.sh page    adding and removing in the Control Panel
#   fingers.sh lock    what opens the lock screen
#   fingers.sh dark    a finger on a screen that is off
#   fingers.sh late    a reader that does not answer when the screen is locked
#   fingers.sh after   what is left when the lock screen ends
#   fingers.sh kept    wrong fingers count on when the keyboard goes and comes back
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
if [ "$1" = dark ]; then
    export MGEM_MINUTE=1
    echo '{ "mainsDim": 0, "mainsOff": 3, "lockAfter": 4 }' > ~/.config/mgem/settings.json
fi
. /mgem/tests/made_up_system.sh
service() { FP_VIRTUAL_DEVICE="$state/reader" STATE_DIRECTORY="$state/prints" exec /usr/libexec/fprintd -t >> "$state/fprintd.log" 2>&1; }
service & fprintd=$!
told registered > /dev/null

# Tells the reader something: "SCAN a" is a touch with the finger a.
reader() {
    python3 -I -c 'import socket, sys
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(sys.argv[2].encode()); s.shutdown(1); s.recv(9)' \
        "$state/reader" "$1" 2> /dev/null
    sleep 0.4
}
stored() { fprintd-list "$(id -un)" | sed -n 's/^ - #.: //p' | xargs; }
ps_count() { cat /proc/[0-9]*/comm 2> /dev/null | grep -c "^$1"; }
is_locked() { hyprctl -j locked | jq -r .locked; }

# The Control Panel as high as the screen, so that its settings are at the places below.
place_panel() {
    hyprctl dispatch 'hl.dsp.window.resize({ x = 700, y = 680, relative = false })' > /dev/null; sleep 0.3
    hyprctl dispatch 'hl.dsp.window.move({ x = 290, y = 34, relative = false })' > /dev/null; sleep 0.5
}
if [ "$1" = page ]; then
    mgem-control > "$state/control.log" 2>&1 &
    sleep 2.5
    place_panel
    point 380 310; click; sleep 0.5
    point 667 164; click; sleep 1
    type "open sesame" -k Return; sleep 0.5
    reader "SCAN a"; reader "RETRY 1"; reader "SCAN a"
    grim /mgem/.project/tools/check/tmp-fingers.png 2> /dev/null
    check "it is not stored before the last touch" "$(stored)" ""
    for _ in 1 2 3; do reader "SCAN a"; done
    check "a finger is added" "$(stored)" right-index-finger
    sleep 0.5; grim /mgem/.project/tools/check/tmp-fingers-done.png 2> /dev/null

    point 593 164; click; sleep 1
    type -k Escape; sleep 0.5
    grim /mgem/.project/tools/check/tmp-fingers-refused.png 2> /dev/null
    check "without the password it is not" "$(stored) $(ps_count fprintd-enroll)" "right-index-finger 0"
    point 593 164; click; sleep 1
    type "open sesame" -k Return; sleep 0.5
    reader "SCAN b"
    point 639 257; click; sleep 0.7
    check "Stop lets go of the reader" "$(stored) $(ps_count fprintd-enroll)" "right-index-finger 0"

    point 667 164; click; sleep 0.4
    point 649 257; click; sleep 1
    grim /mgem/.project/tools/check/tmp-fingers-remove.png 2> /dev/null
    type "open sesame" -k Return; sleep 1
    check "a finger is removed" "$(stored)" ""
    exit "$failed"
fi

# A finger is stored, with the password that fprintd wants for it.
store() {
    fprintd-enroll -f right-index-finger > "$state/enrol.log" 2>&1 &
    sleep 1.5
    type "open sesame" -k Return; sleep 0.5
    for _ in 1 2 3 4 5; do reader "SCAN a"; done
    wait "$!"
}
store
check "a finger is stored" "$(stored)" right-index-finger

if [ "$1" = dark ]; then
    lit() { hyprctl -j monitors | jq -r '.[0].dpmsStatus'; }
    # A minute lasts a second here.
    sleep 6
    check "it is dark and locked" "$(lit) $(is_locked)" "false true"
    reader "SCAN a"; sleep 1.3
    check "a finger opens it and lights the screen" "$(lit) $(is_locked)" "true false"
    sleep 6
    check "and it locks again when nobody comes" "$(lit) $(is_locked)" "false true"
    exit "$failed"
fi
if [ "$1" = late ]; then
    kill "$fprintd"; wait "$fprintd" 2> /dev/null
    mgem-lock wait; sleep 2
    check "without an answer it is locked all the same" "$(is_locked)" true
    service & sleep 6
    reader "SCAN a"; sleep 1
    check "a reader that answers later is used" "$(is_locked)" false
    exit "$failed"
fi
mgem-lock wait; sleep 1.5

if [ "$1" = kept ]; then
    # Takes the last keyboard away and brings it back, so that a new lock screen takes over.
    replug() {
        local process before; before="$(cat "$XDG_RUNTIME_DIR/mgem-lock.guard")"
        for process in /proc/[0-9]*; do
            [ "$(cat "$process/comm" 2> /dev/null)" = wtype ] && kill "${process#/proc/}"
        done
        sleep 0.3; wtype -s 3600000 -k F24 & sleep 3.5
        check "a new lock screen takes over" "$([ "$(cat "$XDG_RUNTIME_DIR/mgem-lock.guard")" != "$before" ] && echo new) $(is_locked)" "new true"
    }
    for _ in 1 2 3; do reader "SCAN b"; done
    sleep 2.5; replug
    # One wrong finger is a whole round when it is cut short.
    reader "SCAN b"; replug
    reader "SCAN a"; sleep 1
    check "after two rounds of wrong fingers none opens it" "$(is_locked)" true
    type "open sesame" -k Return; sleep 1.5
    check "but the password does" "$(is_locked)" false
    mgem-lock wait; sleep 1.5; replug
    reader "SCAN a"; sleep 1
    check "without wrong ones a finger does after it too" "$(is_locked)" false
    exit "$failed"
fi
if [ "$1" = lock ]; then
    grim /mgem/.project/tools/check/tmp-finger-lock.png 2> /dev/null
    reader "SCAN b"
    check "a wrong finger does not unlock" "$(is_locked)" true
    sleep 0.3; grim /mgem/.project/tools/check/tmp-finger-wrong.png 2> /dev/null
    reader "SCAN a"; sleep 1
    check "the right one does" "$(is_locked) $([ -e "$XDG_RUNTIME_DIR/mgem-locked" ] && echo sign)" "false "
    mgem-lock wait; sleep 1.5
    check "it locks again at once" "$(is_locked)" true
    hyprctl eval "hl.dispatch(hl.dsp.exec_cmd('kitty sh -c \"cat > /tmp/typed\"'))" > /dev/null
    (for _ in $(seq 12); do wtype -s 100 x -s 100; done; wtype -k Return) & typing=$!
    sleep 0.5; reader "SCAN a"; sleep 0.8
    check "not while someone types" "$(is_locked)" true
    wait "$typing"; sleep 2.2
    check "but after that" "$(is_locked)" false
    type -k Return -M ctrl -k d -m ctrl; sleep 0.3
    check "and no window got the rest" "$(tr -d '\n' < /tmp/typed)" ""
    mgem-lock wait; sleep 1.5
    for _ in 1 2 3; do reader "SCAN b"; done
    sleep 2.5
    for _ in 1 2 3; do reader "SCAN b"; done
    sleep 2.5
    reader "SCAN a"; sleep 1
    check "after six wrong ones no finger does" "$(is_locked)" true
    type "open sesame" -k Return; sleep 1.5
    check "but the password does" "$(is_locked)" false
    exit "$failed"
fi

type "open sesame" -k Return; sleep 1.2
check "the password opens while a finger is waited for" "$(is_locked)" false
mgem-lock wait
check "and it locks again at once" "$? $(is_locked)" "0 true"
sleep 1.5
# Only the lock screen itself crashes, not its check for a finger, which runs under the same name.
kill -KILL "$(cat "$XDG_RUNTIME_DIR/mgem-lock.guard")"
sleep 3
check "after a crash it is still locked" "$(is_locked)" true
left=0
for process in /proc/[0-9]*; do
    case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in
        quickshell*apps/lock.qml*) [ "$(awk '/^PPid/ { print $2 }' "$process/status")" = 1 ] && left=$((left + 1)) ;;
    esac
done
check "nothing of the old one waits for a finger" "$left" 0
reader "SCAN a"; sleep 1
check "and the new lock screen takes the finger" "$(is_locked)" false
mgem-lock wait; sleep 1.5
# The script first, or it would start a new one itself.
for process in /proc/[0-9]*; do
    case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in *bash*bin/mgem-lock*) kill -KILL "${process#/proc/}" ;; esac
done
kill -KILL "$(cat "$XDG_RUNTIME_DIR/mgem-lock.guard")"
sleep 0.5; mgem-lock wait
sleep 1.5; reader "SCAN a"; sleep 1
check "with the script gone too, the next request brings a new one" "$(is_locked)" false
mkdir -p ~/.config/mgem
echo '{ "fingerUnlock": false }' > ~/.config/mgem/settings.json
mgem-lock wait; sleep 1.5
reader "SCAN a"; sleep 1
check "a finger does nothing where that is off" "$(is_locked)" true
type "open sesame" -k Return; sleep 1.2
exit "$failed"
