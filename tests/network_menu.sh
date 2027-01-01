#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the network in the menu bar in a real MGEM session, with a NetworkManager that is made up,
# made_up_vpn.py in the place of the script that asks about VPNs, and stand-ins for ip, gio and mgem-vpn:
#   network_menu.sh wifi      connecting, disconnecting, a new password, the window
#   network_menu.sh vpn       VPNs, what fails, and what runs only while the menu is open
#   network_menu.sh address   copying, all addresses, the login page
#   network_menu.sh devices   cards that come and go, NetworkManager stopping, Wi-Fi off, many networks
#   network_menu.sh looks     only pictures: dark, large text, a small screen
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session" with LIMIT=200,
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Waits up to five seconds for what a command prints to become this.
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 50); do found="$("${@:3}")"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
picture() { grim "/mgem/.project/tools/check/tmp-netmenu-$1.png" 2> /dev/null; }
. /mgem/tests/made_up_system.sh
MADE_UP="$state/up"; export MADE_UP
mkdir -p "$MADE_UP/bin" "$MADE_UP/qml"
cp -r /usr/share/mgem/qml/Mgem "$MADE_UP/qml/"
cp /mgem/tests/made_up_vpn.py "$MADE_UP/qml/Mgem/Vpn/vpn.py"

# ---- NetworkManager
mock=org.freedesktop.DBus.Mock unit=org.freedesktop.NetworkManager nm=/org/freedesktop/NetworkManager
device="$nm/Devices/wifi"
ask() { gdbus call --system --dest $unit --object-path "$nm" --method "$@" > /dev/null; }
access_point() { ask $mock.AddAccessPoint "$device" "$1" "$2" "00:00:00:00:00:$3" 2 2412 54000 "$4" "$5"; }
start_nm() {
    # The flags that a network with a password has are not among those the template knows.
    python3 -c 'import runpy
from dbusmock.templates.networkmanager import NM80211ApSecurityFlags as Flags
Flags.NAME_MAP[392] = {"key-mgmt": "wpa-psk"}
runpy.run_module("dbusmock", run_name="__main__", alter_sys=True)' \
        --system --template networkmanager >> "$state/nm" 2>&1 &
    nm_pid=$!
    for _ in $(seq 30); do busctl --system status $unit > /dev/null 2>&1 && break; sleep 0.1; done
    ask $mock.AddMethod $unit GetAllDevices "" ao 'ret = self.GetDevices()'
    ask $mock.AddProperties $unit '{"ConnectivityCheckAvailable": <false>, "ConnectivityCheckEnabled": <false>}'
    ask $mock.AddWiFiDevice wifi wlp2s0 30
    access_point ap1 Home 11 80 392
    access_point ap2 Cafe 12 60 0
    access_point ap3 Library 13 45 392
    access_point ap4 Garden 14 30 392
    ask $mock.AddWiFiConnection "$device" home Home wpa-psk
    ask $mock.AddWiFiConnection "$device" garden Garden wpa-psk
    # The template has no way to leave a network.
    gdbus call --system --dest $unit --object-path "$device" --method $mock.AddMethod $unit.Device Disconnect "" "" \
        "self.UpdateProperties('$unit.Device', {'State': dbus.UInt32(30), 'ActiveConnection': dbus.ObjectPath('/')})" \
        > /dev/null
}
start_nm
did() { grep -c "$1" "$state/nm" | sed 's/^[1-9][0-9]*$/yes/'; }

# ---- the commands that the menu runs
stand_in() { printf '#!/bin/sh\n%s\n' "$2" > "$MADE_UP/bin/$1"; chmod +x "$MADE_UP/bin/$1"; }
addresses() { # of the Wi-Fi card
    echo "[{\"ifname\":\"wlp2s0\",\"addr_info\":[{\"family\":\"inet\",\"local\":\"$1\",\"scope\":\"global\"},"`
        `"{\"family\":\"inet6\",\"local\":\"2001:db8:10::24\",\"scope\":\"global\"}]}]" > "$MADE_UP/address"
}
addresses 192.0.2.24
echo '[{"dst":"default","gateway":"192.0.2.1","dev":"wlp2s0","metric":600}]' > "$MADE_UP/route"
touch "$MADE_UP/lines" "$MADE_UP/ran"
echo 's "http://nmcheck.gnome.org/check_network_status.txt"' > "$MADE_UP/uri"
stand_in ip "echo ip >> $MADE_UP/ran
case \"\$*\" in
'-j address show') cat $MADE_UP/address ;;
'-j route show default') cat $MADE_UP/route ;;
*) echo '[]' ;;
esac"
stand_in gio "[ \"\$1\" = open ] || exec /usr/bin/gio \"\$@\"
echo \"\$2\" >> $MADE_UP/opened"
stand_in busctl "case \"\$*\" in
*' Notify '*) echo \"\$*\" >> $MADE_UP/notices; echo 'u 1' ;;
*ConnectivityCheckUri) cat $MADE_UP/uri ;;
*) exec /usr/bin/busctl \"\$@\" ;;
esac"
stand_in gdbus "case \"\$1 \$*\" in
monitor*NetworkManager*)
    until /usr/bin/busctl --system status $unit > /dev/null 2>&1; do sleep 0.2; done
    echo 'The name $unit is owned by :1.1'
    exec tail -n 0 -s 0.1 ---disable-inotify -f $MADE_UP/lines ;;
esac
exec /usr/bin/gdbus \"\$@\""
stand_in nmcli "exit 0"
stand_in mgem-vpn "echo \"\$*\" >> $MADE_UP/vpn-window"

end_shell() {
    local process
    for pattern in '*bin/mgem-shell*' 'quickshell*apps/shell.qml*'; do
        for process in /proc/[0-9]*; do
            # shellcheck disable=SC2254
            case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in $pattern) kill "${process#/proc/}" ;; esac
        done
    done
    sleep 0.5
}
# In the place of the shell that made_up_system.sh started, which began without a NetworkManager.
shell() {
    end_shell
    PATH="$MADE_UP/bin:$PATH" QML_IMPORT_PATH="$MADE_UP/qml:/usr/share/mgem/qml" mgem-shell >> "$MADE_UP/log" 2>&1 &
    for _ in $(seq 100); do grep -q "Configuration Loaded" "$MADE_UP/log" && break; sleep 0.2; done
    sleep 3
}

# ---- the menu
# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.7
menus() { type -M logo -k x -m logo; sleep 0.4; }
# The menu of the network, by keys: to the left of the first menu. Down goes into it, to the first line.
open_menu() { menus; type -k Left; sleep 0.8; type -k Down; }
escape() { type -k Escape; sleep 0.3; }
# To the next line that begins with this letter, and chooses it. h, j, k and l move, unless Shift is held.
choose() {
    for letter in "$@"; do
        case "$letter" in [HJKL]) type -M shift -k "${letter,}" -m shift ;; *) type "$letter" ;; esac
    done
    type -k Return; sleep 0.5
}
windows() { hyprctl -j clients | jq "[.[] | select(.class == \"$1\")] | length"; }
in_use() { hyprctl -j activewindow | jq -r '.class // ""'; }
close_windows() {
    hyprctl -j clients | jq -r '.[] | select(.class == "mgem-network") | .pid' | xargs -r kill; sleep 0.5
}
# What the sign in the bar looks like.
sign() { grim -g "$SIGN" -t ppm - | md5sum; }
changes() {
    local now
    for _ in $(seq 20); do now="$(sign)"; [ "$now" != "$1" ] && break; sleep 0.1; done
    [ "$now" != "$1" ] && echo yes || echo no
}
becomes() {
    for _ in $(seq 20); do [ "$(sign)" = "$1" ] && break; sleep 0.1; done
    [ "$(sign)" = "$1" ] && echo yes || echo no
}
connected() { gdbus call --system --dest $unit --object-path "$device" \
    --method org.freedesktop.DBus.Properties.Get $unit.Device State | grep -o '[0-9]*>' | tail -1; }
# The connection in use fails, as when its password is no longer right.
fails() {
    local active
    active="$(gdbus call --system --dest $unit --object-path "$device" \
        --method org.freedesktop.DBus.Properties.Get $unit.Device ActiveConnection \
        | grep -o "$nm/ActiveConnection/[^']*")"
    signal() { gdbus call --system --dest $unit --object-path "$1" --method $mock.EmitSignal "${@:2}" > /dev/null; }
    ask $mock.SetProperty "$active" $unit.Connection.Active State "<uint32 4>"
    signal "$device" $unit.Device StateChanged uuu "[<uint32 120>, <uint32 60>, <uint32 7>]"
    signal "$active" $unit.Connection.Active StateChanged uu "[<uint32 4>, <uint32 3>]"
    sleep 0.5
    gdbus call --system --dest $unit --object-path "$device" --method $unit.Device.Disconnect > /dev/null
}

if [ "$1" = looks ]; then
    mkdir -p ~/.config/mgem
    # Nothing is checked: the pictures are to be looked at.
    echo '{"dark": true}' > ~/.config/mgem/settings.json
    shell; picture dark-bar; open_menu; picture dark; escape
    echo '{"barFontSize": 24, "fontSize": 24}' > ~/.config/mgem/settings.json
    sleep 1.5; open_menu; picture large; escape
    echo '{}' > ~/.config/mgem/settings.json
    for number in $(seq 10 40); do access_point "many$number" "Network $number" "$number" 10 392; done
    hyprctl eval 'hl.monitor({ output = "", mode = "800x600", position = "auto", scale = 1 })' > /dev/null
    sleep 2; open_menu; picture small; type -k End; picture small-end; escape
    hyprctl eval 'hl.monitor({ output = "", mode = "1920x1080", position = "auto", scale = 1.5 })' > /dev/null
    sleep 2; open_menu; picture scale; escape
    exit 0
fi

# The clock is left out: its width changes with the time, and the sign would move with it. The sign is then the
# last thing of the bar.
mkdir -p ~/.config/mgem
echo '{"barParts": [{"name": "clock", "zone": "hidden"}]}' > ~/.config/mgem/settings.json
shell
SIGN="${SIGN_AT:-1242},4 22x20"
picture bar

if [ "$1" = wifi ]; then
    strong="$(sign)"
    open_menu; picture home
    choose c
    soon "an open network is connected" yes did "ActivateConnection.*ap2\|AddAndActivate.*ap2"
    soon "and it is in use" "100>" connected
    sleep 1; open_menu; picture connected
    type -k Return; sleep 0.5
    soon "a second choice disconnects" "30>" connected
    sleep 1; open_menu; type -k Return; sleep 0.5
    soon "a known one needs no password" yes did "ActivateConnection.*Settings/home"
    check "and none opens a window" "$(windows mgem-network)" 0
    told_of() { cat "$MADE_UP/notices" 2> /dev/null | grep -c "$1: "; }
    activated() { grep -c "ActivateConnection.*Settings/home" "$state/nm"; }

    sleep 2; fails; sleep 1.5
    check "what fails later by itself is not told" "$(told_of Home)" 0
    # Something else connects it, and the refusal is over.
    ask $unit.ActivateConnection "$nm/Settings/home" "$device" /
    sleep 2
    gdbus call --system --dest $unit --object-path "$device" --method $unit.Device.Disconnect > /dev/null
    sleep 1.5; before="$(activated)"
    open_menu; type -k Return; sleep 1
    check "a password that was refused once is tried again" "$(($(activated) - before))" 1
    check "with no window for it" "$(windows mgem-network)" 0

    sleep 1; open_menu; choose L
    soon "a new one with a password opens the window" 1 windows mgem-network
    sleep 2; picture password
    type "open sesame" -k Return
    soon "with it chosen" yes did "AddAndActivate.*open sesame"
    check "nobody else gets the password" "$(grep -c sesame "$MADE_UP/log")" 0

    kitty > /dev/null 2>&1 &
    soon "another window is in use" kitty in_use
    mgem-network Garden > "$state/second" 2>&1
    check "a second start ends by itself" "$?" 0
    soon "and brings the window to the front" mgem-network in_use
    check "there is one" "$(windows mgem-network)" 1
    picture second
    # shellcheck disable=SC2016
    mgem-network '$(touch /tmp/owned) `touch /tmp/owned`; touch /tmp/owned' > "$state/second" 2>&1
    mgem-network --help > "$state/second" 2>&1
    sleep 0.5
    check "a name is never part of a command" "$([ -e /tmp/owned ] && echo ran || echo no)" no
    check "nor an option of the start" "$(windows mgem-network)" 1
    close_windows
    open_menu; type -k Return; sleep 1
    # From now NetworkManager takes what is asked and nothing comes of it.
    ask $mock.AddMethod $unit ActivateConnection ooo o "ret = dbus.ObjectPath('/')"
    open_menu; type -k Return; sleep 5
    refused() { grep -c "Home: " "$MADE_UP/notices" 2> /dev/null; }
    soon "what fails is told in a notice" 1 refused

    # Two names that would pass for others: one ends in a space, one has a letter that takes no room.
    access_point kiosk "Kiosk " 19 70 0
    printf -v unseen 'Home\xf0\x9d\x85\xb3'
    access_point unseen "$unseen" 20 90 0
    nothing="ret = (dbus.ObjectPath('/'), dbus.ObjectPath('/'))"
    ask $mock.AddMethod $unit AddAndActivateConnection 'a{sa{sv}}oo' oo "$nothing"
    sleep 1; open_menu; sleep 1; picture alike; choose K; sleep 5
    drawn() { grep -c "Kiosk␣: " "$MADE_UP/notices"; }
    soon "a notice calls a network what its line did" 1 drawn
    mgem-network > "$state/second" 2>&1 &
    sleep 2.5; picture alike-window
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-network") | .at | join(" ")')
    # The names in the first row, which is Home, and in the fifth, its twin with the letter that takes no room.
    row() { grim -g "$((x + 20)),$((y + $1)) 200x20" -t ppm - | md5sum; }
    check "the window tells them apart" "$([ "$(row 95)" != "$(row 215)" ] && echo yes)" yes
    close_windows
    cp "$MADE_UP/notices" /mgem/.project/tools/check/tmp-netmenu-notices 2> /dev/null

elif [ "$1" = vpn ]; then
    # The dot is escaped so that grep does not count itself.
    helpers() { cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' '\n' | grep -c "$MADE_UP/qml/Mgem/Vpn/vpn[.]py"; }
    told() { sleep 0.5; paste -sd, "$MADE_UP/told" 2> /dev/null; rm -f "$MADE_UP/told"; }
    say() { printf '%s\n' "$1" > "$MADE_UP/new"; mv "$MADE_UP/new" "$MADE_UP/now"; sleep 1; }
    check "no helper for VPNs while no menu is open" "$(helpers)" 0
    check "nor are addresses read" "$(grep -c ip "$MADE_UP/ran")" 0
    open_menu; picture vpn
    check "it runs while the menu is" "$(helpers)" 1
    choose a
    check "a VPN goes up" "$(told)" "connect uuid=a"
    soon "and the helper goes" 0 helpers
    before="$(grep -c ip "$MADE_UP/ran")"
    echo "/org/freedesktop/NetworkManager/IP4Config/3: changed" >> "$MADE_UP/lines"; sleep 1
    check "a change with no menu reads nothing" "$(grep -c ip "$MADE_UP/ran")" "$before"

    open_menu; choose o
    soon "one that wants a name opens the window" o cat "$MADE_UP/vpn-window"
    rm -f "$MADE_UP/vpn-window"; told > /dev/null
    open_menu; say '{"failed": {"uuid": "a", "reason": "login"}}'
    check "a VPN that fails is told of" "$(grep -c 'Attic: The server did not let you in.' "$MADE_UP/notices")" 1
    say '{"asked": {"uuid": "a", "secret": "password", "again": false}}'
    check "a password is not asked for in the menu" "$(told)" "answer text=None"
    check "but in the window" "$(cat "$MADE_UP/vpn-window" 2> /dev/null)" a
    escape

    # The window itself takes one to choose, from the command too.
    end_shell
    MGEM_CHOOSE=Office QML_IMPORT_PATH="$MADE_UP/qml" \
        quickshell --no-duplicate --path /usr/share/mgem/apps/vpn.qml > "$MADE_UP/window" 2>&1 &
    sleep 3; picture window-office
    office="$(grim -g "320,100 640x500" -t ppm - | md5sum)"
    /mgem/bin/mgem-vpn Attic; sleep 1.5; picture window-attic
    check "a second start ends by itself" "$(windows mgem-vpn)" 1
    [ "$(grim -g "320,100 640x500" -t ppm - | md5sum)" != "$office" ] && other=yes || other=no
    check "and chooses in the window that is there" "$other" yes

elif [ "$1" = address ]; then
    copied() { wl-paste --no-newline 2> /dev/null; }
    # Home is the first line.
    open_menu; type -k Return; sleep 1
    open_menu; choose 1
    soon "the address of the VPN is copied" 198.51.100.7 copied
    picture copied
    choose 1
    soon "and the card's, the menu being still there" 192.0.2.24 copied
    addresses 192.0.2.99
    echo "/org/freedesktop/NetworkManager/IP4Config/3: changed" >> "$MADE_UP/lines"; sleep 1.5
    picture changed
    type -k Return; sleep 0.5
    soon "an address that changes is read anew, and stays marked" 192.0.2.99 copied
    choose a; picture all
    type -k Down; type -k Return; sleep 0.5
    soon "all addresses" 2001:db8:10::24 copied
    type -k Left; sleep 0.4; picture back
    # "All addresses" stands third from the end.
    type -k End; type -k Up; type -k Up; type -k Right; sleep 0.4
    type -k Return; sleep 0.3
    soon "Left leads back out of them, and Right into them" 192.0.2.99 copied
    type -k Right; sleep 0.3; picture beside
    escape

    strong="$(sign)"
    ask $mock.SetConnectivity 2
    check "a login page has its sign" "$(changes "$strong")" yes
    open_menu; picture login; type -k Return; sleep 0.5
    soon "the page is opened" http://example.com/ cat "$MADE_UP/opened"
    rm -f "$MADE_UP/opened"
    echo 's "http://fedoraproject.org/static/hotspot.txt"' > "$MADE_UP/uri"
    open_menu; picture login-fedora; type -k Return; sleep 0.5
    soon "with Fedora's server too" http://example.com/ cat "$MADE_UP/opened"
    rm -f "$MADE_UP/opened"
    echo 's "http://example.com/check.txt"' > "$MADE_UP/uri"
    open_menu; picture login-without; type -k Return; sleep 0.5
    check "but with no other" "$(cat "$MADE_UP/opened" 2> /dev/null)" ""

elif [ "$1" = devices ]; then
    signal() { gdbus call --system --dest $unit --object-path "$nm" --method $mock.EmitSignal "$@" > /dev/null; }
    nothing="$(sign)"
    # Home is the first line. The sign is then that of a strong network.
    home() { open_menu; type -k Return; sleep 2; }
    home
    strong="$(sign)"
    open_menu; choose t
    soon "Wi-Fi is switched off" yes did "Set .*WirelessEnabled.*[Ff]alse"
    # The template does not drop the network with the radio, as NetworkManager does.
    gdbus call --system --dest $unit --object-path "$device" --method $unit.Device.Disconnect > /dev/null
    check "and the sign says so" "$(changes "$nothing")" yes
    picture off
    open_menu; type -k Return; sleep 0.5
    check "and on again" "$(becomes "$nothing")" yes
    home

    ask $mock.AddEthernetDevice eth enp1s0 100
    check "a cable that is plugged in" "$(changes "$strong")" yes
    picture cable; open_menu; picture cable-menu; escape
    # The card is taken out.
    signal $unit DeviceRemoved o "[<objectpath '$nm/Devices/eth'>]"
    ask $mock.RemoveObject "$nm/Devices/eth"
    check "and a card that is taken out" "$(becomes "$strong")" yes

    open_menu
    kill "$nm_pid"; sleep 1.5; picture gone; escape
    check "NetworkManager stopping" "$(becomes "$nothing")" yes
    start_nm
    sleep 2; home
    check "and starting again" "$(becomes "$strong")" yes

    end_shell; kill "$nm_pid"; sleep 1
    shell
    absent="$(sign)"
    start_nm
    sleep 6
    check "NetworkManager that starts after the shell is shown" "$(changes "$absent")" yes
    home
    check "and has its menu" "$(becomes "$strong")" yes

    for number in $(seq 10 35); do access_point "many$number" "Network $number" "$number" 10 392; done
    sleep 1; open_menu; picture many
    choose c
    soon "the strongest are among those listed" yes did "AddAndActivateConnection.*ap2"
    sleep 1; open_menu
    choose m
    soon "the rest are in the window" 1 windows mgem-network
    close_windows
    scans() { grep -c RequestScan "$state/nm"; }
    sleep 12; before="$(scans)"; sleep 12
    check "no networks are looked for with the menu closed" "$(scans)" "$before"
    open_menu; sleep 1
    check "but with it open" "$([ "$(scans)" -gt "$before" ] && echo yes)" yes
    escape
else
    echo "network_menu.sh wifi|vpn|address|devices|looks"; exit 2
fi
cp "$MADE_UP/log" "/mgem/.project/tools/check/tmp-netmenu-$1.log"
cp "$state/nm" "/mgem/.project/tools/check/tmp-netmenu-$1.nm"
exit "$failed"
