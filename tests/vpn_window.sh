#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the VPN window in a real MGEM session, with made_up_vpn.py in the place of the script that
# asks NetworkManager. tests/vpn.py tests that one.
#   vpn_window.sh use      connecting, a password, settings, removing
#   vpn_window.sh import   a file
#   vpn_window.sh make     a new one
#   vpn_window.sh stuck    the same with an nmcli that hangs
#   vpn_window.sh cut      another VPN fails, and one asks for a password, while a new one is typed
#   vpn_window.sh bar      the sign in the menu bar, with stand-ins for gdbus and nmcli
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
windows() { hyprctl -j clients | jq '[.[] | select(.class == "mgem-vpn")] | length'; }
# A place in the newest window of the program, from its corner.
at() {
    local x y
    read -r x y < <(hyprctl -j clients | jq -r '[.[] | select(.class == "mgem-vpn")] | min_by(.focusHistoryID) | .at | join(" ")')
    point $((x + $1)) $((y + $2))
}
pick() { at 100 $((61 + 30 * ($1 - 1) - 15)); click; sleep 0.3; }   # a row of the list, from 1
main() { at 530 606; click; sleep 0.3; }     # the button at the right
yes() { type -k Return; sleep 0.3; }         # in a small window that asks

if [ "$1" = bar ] || [ "$1" = stuck ]; then
    mkdir "$MADE_UP/bin"; touch "$MADE_UP/lines" "$MADE_UP/active"; echo 0 > "$MADE_UP/slow"
    printf '#!/bin/sh\ncase "$*" in *NetworkManager*) exec tail -n 0 -s 0.1 ---disable-inotify -f %s/lines ;; esac\nexec /usr/bin/gdbus "$@"\n' "$MADE_UP" \
        > "$MADE_UP/bin/gdbus"
    printf '#!/bin/sh\ncd %s; long="$(cat slow)" had="$(cat active)"\necho asked >> told; sleep "$long"; echo "$had"\n' \
        "$MADE_UP" > "$MADE_UP/bin/nmcli"
    chmod +x "$MADE_UP"/bin/*
    for process in /proc/[0-9]*; do
        case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in *bin/mgem-shell* | quickshell*apps/shell.qml*) kill "${process#/proc/}" ;; esac
    done
    sleep 0.5; PATH="$MADE_UP/bin:$PATH" mgem-shell > "$MADE_UP/log" 2>&1 &
    sleep 3
    # What is in the bar beside the clock.
    sign() { grim -g "1068,4 44x20" -t ppm - | md5sum; }
    tell() { echo "/org/freedesktop/NetworkManager/ActiveConnection/2: org.freedesktop.NetworkManager.$1" >> "$MADE_UP/lines"; sleep 1; }
    # Until nmcli has been started once more.
    asked() { for _ in {1..50}; do [ -e "$MADE_UP/told" ] && break; sleep 0.1; done; rm "$MADE_UP/told"; }
    check "what there is at first is looked at once" "$(told)" asked
    before="$(sign)"
    if [ "$1" = stuck ]; then
        echo 100 > "$MADE_UP/slow"; tell "Connection.Active.StateChanged (uint32 1, uint32 1)"; asked
        echo 0 > "$MADE_UP/slow"; echo "vpn:activated" > "$MADE_UP/active"
        tell "Connection.Active.StateChanged (uint32 2, uint32 1)"; sleep 11
        [ "$(sign)" != "$before" ] && shown=yes || shown=no
        check "a VPN is shown though nmcli hung before" "$shown" yes
        exit "$failed"
    fi
    echo "wireguard:activated" > "$MADE_UP/active"; tell "AccessPoint 'Strength'"
    check "news of Wi-Fi is no reason to look" "$(told)" ""
    tell "Connection.Active.StateChanged (uint32 2, uint32 1)"; picture bar
    check "a VPN that comes up is looked for" "$(told)" asked
    [ "$(sign)" != "$before" ] && shown=yes || shown=no
    check "and shown" "$shown" yes
    point 1090 14; click; sleep 2.5
    check "a click opens the window" "$(windows)" 1
    : > "$MADE_UP/active"; tell "Connection.Active.StateChanged (uint32 4, uint32 2)"
    for _ in {1..20}; do [ "$(sign)" = "$before" ] && break; sleep 0.1; done
    [ "$(sign)" = "$before" ] && shown=no || shown=yes
    check "it goes with the VPN" "$shown" no
    told > /dev/null
    echo 3 > "$MADE_UP/slow"; tell "Connection.Active.StateChanged (uint32 1, uint32 1)"; asked
    echo 0 > "$MADE_UP/slow"; echo "vpn:activated" > "$MADE_UP/active"; tell "Connection.Active.StateChanged (uint32 2, uint32 1)"; sleep 4
    [ "$(sign)" = "$before" ] && shown=no || shown=yes
    check "one that comes up while nmcli is slow is not missed" "$shown" yes
    exit "$failed"
fi

mkdir "$MADE_UP/qml"; cp -r /usr/share/mgem/qml/Mgem "$MADE_UP/qml/"
cp /mgem/tests/made_up_vpn.py "$MADE_UP/qml/Mgem/Vpn/vpn.py"
QML_IMPORT_PATH="$MADE_UP/qml" quickshell --path /usr/share/mgem/apps/vpn.qml > "$MADE_UP/log" 2>&1 &
sleep 2.5; picture start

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
    at 380 606; click; sleep 0.4; picture settings
    type -k Down -k Down -k Return; sleep 0.3; picture tailscale; main
    check "Tailscale is put outside" "$(told)" "change uuid=o tailscale=False"
    picture outside
    type -k Escape; sleep 0.3; at 267 606; click; sleep 1; picture remove
    type -k Escape; check "removing is asked about first" "$(told)" ""
    at 267 606; click; sleep 1; yes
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

if [ "$1" = cut ]; then
    now() { echo "$1" > "$MADE_UP/.now"; mv "$MADE_UP/.now" "$MADE_UP/now"; sleep 0.7; }
    pick 5; main; sleep 0.3; type "Barn" -k Return; sleep 0.2; told > /dev/null
    now '{"failed": {"uuid": "a", "reason": "network"}}'; picture cut
    type -k Down -k Return; sleep 0.2; type "10.0.0.2/24" -k Return; type "servers-key" -k Return
    now '{"asked": {"uuid": "o", "secret": "password", "again": false}}'; picture asked
    type "open sesame" -k Return; sleep 0.3
    check "the password goes to the one that asked" "$(told)" "answer text=right"
    picture back
    type "vpn.example.org:1" -k Return -k Return; sleep 0.3
    type -k Down -k Return; sleep 0.3; main; sleep 0.5; picture done
    check "what was typed before both is still there" \
        "$(told | grep -o "name=Barn.*10.0.0.2/24.*servers-key.*vpn.example.org:1" | wc -l)" 1
fi

if [ "$1" = make ]; then
    pick 5; main; sleep 0.3
    check "a key is made at once" "$(told)" "key private=None"
    picture fields
    type "Office" -k Return; sleep 0.2; type -k Down -k Return; sleep 0.2; type "10.0.0.2/24" -k Return
    type "servers-key" -k Return; type "bad" -k Return; picture typed
    type -k Return; sleep 0.3
    type -k Up -k Return; sleep 0.3; main; sleep 0.3; picture more
    wl-copy pasted-key; sleep 0.3
    type -M ctrl v -m ctrl; sleep 0.2; type -k Return
    check "a private key can be pasted" "$(told)" "key private=pasted-key"
    picture pasted
    type -k Return -k Return -k Return; sleep 0.3; main; sleep 0.5; picture wrong
    check "all goes to the helper" "$(told | sed 's/given=.*endpoint.: .\([a-z]*\).*/\1/')" "make kind=wireguard name=Office bad"
    type -M ctrl a -m ctrl "vpn.example.org:1" -k Return; picture mended
    type -k Return -k Return -k Return -k Return -k Return; sleep 0.3; main; sleep 0.5
    check "once it is right it is added" "$(told | grep -o 'add name=.*')" "add name=Office"
    check "no key is in the window's log" "$(grep -c pasted-key "$MADE_UP/log")" 0
    picture made
    check "and nothing went wrong on the way" "$(grep -c TypeError "$MADE_UP/log")" 0
fi
exit "$failed"
