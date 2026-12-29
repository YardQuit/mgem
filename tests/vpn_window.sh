#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the VPN window in a real MGEM session, with made_up_vpn.py in the place of the script that
# asks NetworkManager. tests/vpn.py tests that one.
#   vpn_window.sh use      connecting, a password, settings, removing
#   vpn_window.sh import   a file
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives
# it "point", "click" and "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This is for the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-vpn-$1.png" 2> /dev/null; }
MADE_UP="$(mktemp -d)"; export MADE_UP
told() { # what was asked for since the last time
    sleep 0.5; paste -sd, "$MADE_UP/told" 2> /dev/null; rm -f "$MADE_UP/told"
}
# A place in the newest window of the program, from its corner.
at() {
    local x y
    read -r x y < <(hyprctl -j clients | jq -r '[.[] | select(.class == "mgem-vpn")] | min_by(.focusHistoryID) | .at | join(" ")')
    point $((x + $1)) $((y + $2))
}
pick() { at 100 $((61 + 30 * ($1 - 1) - 15)); click; sleep 0.3; }   # a row of the list, from 1
main() { at 530 564; click; sleep 0.3; }     # the button at the right
yes() { type -k Return; sleep 0.3; }         # in a small window that asks

mkdir "$MADE_UP/qml"; cp -r /usr/share/mgem/qml/Mgem "$MADE_UP/qml/"
cp /mgem/tests/made_up_vpn.py "$MADE_UP/qml/Mgem/Vpn/vpn.py"
QML_IMPORT_PATH="$MADE_UP/qml" quickshell --path /usr/share/mgem/apps/vpn.qml > "$MADE_UP/log" 2>&1 &
sleep 2.5; picture start
windows() { hyprctl -j clients | jq '[.[] | select(.class == "mgem-vpn")] | length'; }

if [ "$1" = use ]; then
    pick 1; main
    check "one of another program is left alone" "$(told)" ""
    pick 2; main
    check "one is connected" "$(told)" "connect uuid=a"
    picture silent
    # Connected ones are above the others.
    pick 3; main; picture name
    check "one without a name for the server is not connected yet" "$(told)" ""
    type "ann" -k Return; picture password
    check "one that wants a password is asked to connect" "$(told)" "change uuid=o username=ann,connect uuid=o"
    type "wrong words" -k Return
    check "what is typed goes to it" "$(told)" "answer text=wrong"
    picture again; type "open sesame" -k Return
    check "and again after a wrong one" "$(told)" "answer text=right"
    picture connected
    check "no password is in the window's log" "$(grep -c 'sesame\|wrong words' "$MADE_UP/log")" 0
    at 380 564; click; sleep 0.4; picture settings
    type -k Down -k Down -k Return; sleep 0.3; picture tailscale; main
    check "Tailscale is put outside" "$(told)" "change uuid=o tailscale=False"
    picture outside
    type -k Escape; sleep 0.3; at 267 564; click; sleep 1; picture remove
    type -k Escape; check "removing is asked about first" "$(told)" ""
    at 267 564; click; sleep 1; yes
    check "and done after that" "$(told)" "remove uuid=o"
    pick 4; pick 3; type -k Escape; sleep 0.5
    check "Escape closes the window" "$(windows)" 0
fi

if [ "$1" = import ]; then
    echo x > ~/barn.conf; echo x > ~/bad.conf
    pick 4; main; sleep 1; type "bad" -k Return; sleep 0.5; picture refused
    check "a file is looked at" "$(told)" "look path=$HOME/bad.conf"
    check "a refused one is not asked about" "$(windows)" 1
    main; sleep 1; type "barn" -k Return; sleep 1.2; picture question
    check "another one too" "$(told)" "look path=$HOME/barn.conf"
    type -k Escape
    check "nothing is added without a yes" "$(told)" ""
    main; sleep 1; type "barn" -k Return; sleep 1.2; yes
    check "it is added after one" "$(told)" "look path=$HOME/barn.conf,add name=Barn"
    picture added
fi
exit "$failed"
