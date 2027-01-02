#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the windows for connections in a real MGEM session, with a NetworkManager and a
# BlueZ that are made up:
#   network.sh wifi        cable and Wi-Fi
#   network.sh bluetooth   pairing, and what devices ask for it
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Waits up to three seconds for what a command prints to become this.
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 30); do found="$("${@:3}")"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
picture() { grim "/mgem/.project/tools/check/tmp-$1.png" 2> /dev/null; }
. /mgem/tests/made_up_system.sh
# A place in the window, from its corner.
at() {
    local x y
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class | startswith("mgem-")) | .at | join(" ")')
    point $((x + $1)) $((y + $2))
}

pick() { at 100 "$1"; click; sleep 0.4; }   # a row of the list
main() { at 369 501; click; sleep 0.3; }     # the button at the right

if [ "$1" = wifi ]; then
    mock=org.freedesktop.DBus.Mock nm=/org/freedesktop/NetworkManager
    # The flags that a network with a password has are not among those the template knows.
    python3 -c 'import runpy
from dbusmock.templates.networkmanager import NM80211ApSecurityFlags as Flags
Flags.NAME_MAP[392] = {"key-mgmt": "wpa-psk"}
runpy.run_module("dbusmock", run_name="__main__", alter_sys=True)' --system --template networkmanager > "$state/nm" 2>&1 &
    for _ in $(seq 30); do busctl --system status org.freedesktop.NetworkManager > /dev/null 2>&1 && break; sleep 0.1; done
    nm() { gdbus call --system --dest org.freedesktop.NetworkManager --object-path "$nm" --method "$@"; }
    nm $mock.AddMethod org.freedesktop.NetworkManager GetAllDevices "" ao 'ret = self.GetDevices()' > /dev/null
    nm $mock.AddProperties org.freedesktop.NetworkManager \
        '{"ConnectivityCheckAvailable": <false>, "ConnectivityCheckEnabled": <false>}' > /dev/null
    nm $mock.AddEthernetDevice eth enp1s0 100 > /dev/null
    nm $mock.AddWiFiDevice wifi wlp2s0 30 > /dev/null
    device="$nm/Devices/wifi"
    # Mode 2 has a base station; the security flags are those of WPA2 with a password.
    nm $mock.AddAccessPoint "$device" ap1 Home 00:00:00:00:00:11 2 2412 54000 80 392 > /dev/null
    nm $mock.AddAccessPoint "$device" ap2 Cafe 00:00:00:00:00:12 2 2412 54000 40 0 > /dev/null
    printf -v odd 'Trap\u202egnp'
    nm $mock.AddAccessPoint "$device" ap3 "$odd" 00:00:00:00:00:13 2 2412 54000 20 392 > /dev/null
    mgem-network > "$state/window" 2>&1 &
    sleep 2.5; picture wifi
    connected() { gdbus call --system --dest org.freedesktop.NetworkManager --object-path "$device" \
        --method org.freedesktop.DBus.Properties.Get org.freedesktop.NetworkManager.Device State | grep -o '[0-9]*>' | tail -1; }
    did() { grep -c "$1" "$state/nm" | sed 's/^[1-9][0-9]*$/yes/'; }
    pick 132; type "open sesame"; picture wifi-password; type -k Return
    soon "a password is given to NetworkManager" yes did "AddAndActivate.*open sesame"
    soon "and it connects" "100>" connected
    check "nobody else gets the password" "$(grep -c sesame "$state/window")" 0
    sleep 0.5; picture wifi-connected
    active="$nm/ActiveConnection/0" unit=org.freedesktop.NetworkManager
    nm $mock.SetProperty "$active" $unit.Connection.Active State "<uint32 4>" > /dev/null
    # What NetworkManager says when a password is wrong.
    signal() { gdbus call --system --dest $unit --object-path "$1" --method $mock.EmitSignal "${@:2}" > /dev/null; }
    signal "$device" $unit.Device StateChanged uuu "[<uint32 120>, <uint32 60>, <uint32 7>]"
    signal "$active" $unit.Connection.Active StateChanged uu "[<uint32 4>, <uint32 3>]"
    sleep 0.5; picture wifi-refused
    type "other words" -k Return
    soon "after a wrong password another is asked for" yes did "Update.*other words"
    pick 162; main; sleep 0.5
    soon "an open network needs none" yes did "ActivateConnection.*ap2"
    at 247 61; click
    soon "Wi-Fi is switched off" yes did "Set .*WirelessEnabled.*[Ff]alse"
    cp "$state/nm" /mgem/.project/tools/check/tmp-nm.log; picture wifi-off
    exit "$failed"
fi

/mgem/tests/made_up_bluez.py "$state" > "$state/bluez" 2>&1 &
sleep 0.7; rm -f "$state/told"
mgem-bluetooth > "$state/window" 2>&1 &
sleep 2.5; picture bluetooth
check "the window looks for devices" "$(grep -cx StartDiscovery "$state/calls")" 1
told_of() { paste -sd, "$state/told" 2> /dev/null | sed "s/dev_AA_00_00_00_00_0//g"; }
begin() { rm -f "$state/told"; pick "$1"; main; }
begin 165; click; sleep 1; picture bluetooth-confirm
check "a click that was on its way is no answer" "$(told_of)" ""
at 304 501; click
soon "a number that is not the same is refused" "RequestConfirmation None" told_of
begin 135; sleep 0.4; picture bluetooth-failed
soon "a code to type is shown" "DisplayPasskey ()" told_of
logged() { grep -q "Pairing: org.bluez.Error.AuthenticationFailed: .*Authentication $1Failed" "$state/window" && echo yes; }
soon "what BlueZ says is logged as it is shown" yes logged $'\xef\xbf\xbd'
begin 195; sleep 0.5; picture bluetooth-code; type "0000" -k Return
soon "a code is typed" "RequestPinCode ('0000',),4 Trusted True" told_of
sleep 0.5; begin 135
soon "what is asked about another device is refused" "RequestConfirmation None,RequestAuthorization None,1 Trusted True" told_of
sleep 0.5; begin 195; sleep 1.2; main
soon "the same number is accepted" "RequestConfirmation (),3 Trusted True" told_of
sleep 0.6; picture bluetooth-paired
begin 105; at 259 501; click; sleep 0.3
check "it stops while a device is paired" "$(grep -q StopDiscovery "$state/calls" && echo yes)" yes
sleep 2; rm -f "$state/calls"
gdbus call --system --dest org.bluez --object-path / --method org.mgem.Test.Do exchange > /dev/null; sleep 1.5
check "it looks with an adapter that takes another's place" "$(grep -cx StartDiscovery "$state/calls")" 1
check "it never answers for everyone" "$(grep -c default "$state/told")" 0
exit "$failed"
