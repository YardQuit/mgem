#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks Bluetooth in the menu bar in a real MGEM session, with a BlueZ that is made up, made_up_bluez.py, and
# stand-ins for gdbus's news of logind, the notices and mgem-bluetooth:
#   bluetooth_menu.sh menu      connecting, disconnecting, what fails, the switch, the window
#   bluetooth_menu.sh trouble   what BlueZ refuses, lines that move or flap, a second window
#   bluetooth_menu.sh devices   BlueZ and adapters that come and go, names, the keys between the menus
#   bluetooth_menu.sh looks     only pictures: dark, large text, a small screen
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session" with LIMIT=170,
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
picture() { grim "/mgem/.project/tools/check/tmp-btmenu-$1.png" 2> /dev/null; }
. /mgem/tests/made_up_system.sh
MADE_UP="$state/up"; export MADE_UP
mkdir -p "$MADE_UP/bin"

stand_in() { printf '#!/bin/sh\n%s\n' "$2" > "$MADE_UP/bin/$1"; chmod +x "$MADE_UP/bin/$1"; }
touch "$MADE_UP/lines" "$MADE_UP/notices" "$state/calls"
stand_in busctl "case \"\$*\" in
*' Notify '*) echo \"\$*\" >> $MADE_UP/notices; echo 'u 1' ;;
*) exec /usr/bin/busctl \"\$@\" ;;
esac"
# What logind tells is written by the test.
stand_in gdbus "case \"\$1 \$*\" in
monitor*login1*)
    echo 'The name org.freedesktop.login1 is owned by :1.1'
    exec tail -n 0 -s 0.1 ---disable-inotify -f $MADE_UP/lines ;;
esac
exec /usr/bin/gdbus \"\$@\""
stand_in mgem-bluetooth "echo ran >> $MADE_UP/window"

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
shell() {
    end_shell
    PATH="$MADE_UP/bin:$PATH" mgem-shell >> "$MADE_UP/log" 2>&1 &
    for _ in $(seq 100); do grep -q "Configuration Loaded" "$MADE_UP/log" && break; sleep 0.2; done
    sleep 2
}

start_bluez() { # what more it is told at the start
    /mgem/tests/made_up_bluez.py "$state" "$@" >> "$state/bluez" 2>&1 &
    bluez=$!
    for _ in $(seq 30); do busctl --system status org.bluez > /dev/null 2>&1 && break; sleep 0.1; done
}
bluez_do() { gdbus call --system --dest org.bluez --object-path / --method org.mgem.Test.Do "$1" > /dev/null; }
three() {
    bluez_do adapter
    bluez_do "device 1 Ears audio-headphones 80"
    bluez_do "device 2 Keys input-keyboard"
    bluez_do "device 3 Mouse input-mouse"
}
calls() { paste -sd, "$state/calls" | sed "s/dev_AA_00_00_00_00_0//g"; rm -f "$state/calls"; touch "$state/calls"; }
notices() { grep -c "could not be connected" "$MADE_UP/notices"; }

# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.7
menus() { type -M logo -k x -m logo; sleep 0.4; }
# The menu of Bluetooth, by keys: to the left of the first menu while there is no network. Down goes into it.
open_menu() { menus; type -k Left; sleep 0.6; type -k Down; }
escape() { type -k Escape; sleep 0.3; }
# To the next line that begins with this letter, and chooses it. h, j, k and l move, unless Shift is held.
choose() {
    case "$1" in [HJKL]) type -M shift -k "${1,}" -m shift ;; *) type "$1" ;; esac
    type -k Return; sleep 0.5
}

# The clock is left out: its width changes with the time, and the sign would move with it. The sign is then the
# last thing of the bar.
mkdir -p ~/.config/mgem
echo '{"barParts": [{"name": "clock", "zone": "hidden"}], "sleepLocks": false}' > ~/.config/mgem/settings.json
end_of_bar() { grim -g "1200,4 76x20" -t ppm - | md5sum; }
changes() {
    for _ in $(seq 30); do [ "$(end_of_bar)" != "$1" ] && break; sleep 0.1; done
    [ "$(end_of_bar)" != "$1" ] && echo yes || echo no
}
becomes() {
    for _ in $(seq 30); do [ "$(end_of_bar)" = "$1" ] && break; sleep 0.1; done
    [ "$(end_of_bar)" = "$1" ] && echo yes || echo no
}

if [ "$1" = menu ]; then
    start_bluez none
    shell; absent="$(end_of_bar)"
    three
    check "an adapter has its sign" "$(changes "$absent")" yes
    sleep 0.5; on="$(end_of_bar)"; picture bar

    open_menu; picture on; type -k Return; sleep 0.5
    soon "a device is connected" "Connect 1" calls
    check "and the sign says so" "$(changes "$on")" yes
    connected="$(end_of_bar)"; picture connected
    open_menu; picture menu-connected; type -k Return; sleep 0.5
    soon "a second choice disconnects" "Disconnect 1" calls
    check "and the sign is as before" "$(becomes "$on")" yes
    check "of which nothing is told" "$(notices)" 0

    bluez_do "connect 2 fail"
    open_menu; choose K
    soon "what fails is told" 1 notices
    sleep 1
    check "once" "$(notices)" 1
    check "naming the device" "$(grep -c "Keys: It could not be connected." "$MADE_UP/notices")" 1
    calls > /dev/null

    bluez_do "connect 3 hang"
    open_menu; choose m
    open_menu; picture working; choose m
    soon "one on its way is given up" "Connect 3,Disconnect 3" calls
    sleep 3
    check "with no notice" "$(notices)" 1

    open_menu; type -k Return; sleep 0.5
    bluez_do "set 1 Connected false"; sleep 3
    check "a device that is switched off is not told of" "$(notices)" 1
    calls > /dev/null

    # The same call given up from elsewhere is told of, but not while the computer goes to sleep.
    from_elsewhere() {
        busctl --system call org.bluez /org/bluez/hci0/dev_AA_00_00_00_00_03 org.bluez.Device1 Disconnect
    }
    open_menu; choose m; from_elsewhere
    soon "a connection that ends before it is made is told" 2 notices
    open_menu; choose m
    echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)" >> "$MADE_UP/lines"
    sleep 1; from_elsewhere; sleep 3
    check "but not when the computer goes to sleep" "$(notices)" 2
    echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)" >> "$MADE_UP/lines"
    sleep 1; calls > /dev/null

    # The menu stays as it was opened, whatever connects meanwhile.
    open_menu; bluez_do "set 3 Connected true"; sleep 1; picture kept; type -k Home; type -k Return; sleep 0.5
    soon "the first line is still that of the first device" "Connect 1" calls
    bluez_do "set 3 Connected false"; bluez_do "set 1 Connected false"; sleep 0.5

    powered() { grep -c "hci0 Powered $1" "$state/told" 2> /dev/null; }
    bluez_do "connect 3 hang"
    open_menu; choose m; open_menu; choose t
    soon "Bluetooth is switched off" 1 powered False
    check "with its sign" "$(changes "$on")" yes
    sleep 3
    check "and what was being connected is not told of" "$(notices)" 2
    off="$(end_of_bar)"; picture off-bar
    open_menu; picture off; type -k Return; sleep 0.5
    soon "and on again" 1 powered True
    check "with its sign" "$(becomes "$on")" yes

    bluez_do "set adapter PowerState off-blocked"; bluez_do "set adapter Powered false"
    check "held off by a switch it looks off" "$(becomes "$off")" yes
    open_menu; picture blocked; escape
    bluez_do "set adapter PowerState on"; bluez_do "set adapter Powered true"; sleep 0.5

    open_menu; choose b
    soon "the window is opened" ran cat "$MADE_UP/window"

    # With the pointer: the sign, then the first device, which stands two lines below the heading's top.
    calls > /dev/null
    point 1266 14; click; sleep 0.6; picture clicked
    point 1100 68; sleep 0.1; click; sleep 0.5
    soon "the pointer chooses too" "Connect 1" calls

    check "no search for devices was started or stopped" "$(grep -c Discovery "$state/calls")" 0
    bluez_do "set adapter Discovering true"
    shell
    check "nor one that another program has started" "$(grep -c Discovery "$state/calls")" 0

elif [ "$1" = devices ]; then
    # A BlueZ that is stopped stays stopped: the bus would start it for whoever asks after it.
    mkdir -p ~/.local/share/dbus-1/services
    printf '[D-BUS Service]\nName=org.bluez\nExec=/usr/bin/touch %s\n' "$MADE_UP/started" \
        > ~/.local/share/dbus-1/services/org.bluez.service
    busctl --system call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig
    shell; absent="$(end_of_bar)"; sleep 1
    check "the bar does not have BlueZ started" "$([ -e "$MADE_UP/started" ] && echo started || echo not)" not
    rm ~/.local/share/dbus-1/services/org.bluez.service
    busctl --system call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig
    start_bluez none
    sleep 1
    check "BlueZ without an adapter has no sign" "$(end_of_bar)" "$absent"
    three
    check "BlueZ that came after the shell, with an adapter" "$(changes "$absent")" yes
    sleep 0.5; on="$(end_of_bar)"
    open_menu; picture late; type -k Return; sleep 0.5
    soon "has its menu" "Connect 1" calls
    sleep 0.5
    bluez_do "set 1 Connected false"; sleep 0.5

    below() { grim -g "960,40 320x200" -t ppm - | md5sum; }
    desk="$(below)"
    open_menu; bluez_do "adapter off"
    check "an adapter that is taken out takes its sign" "$(becomes "$absent")" yes
    picture gone
    check "and its menu" "$(below)" "$desk"
    # A menu that the bar still took for open would only be closed by the key.
    first() { grim -g "0,40 320x200" -t ppm - | md5sum; }
    shut="$(first)"; menus; sleep 0.5
    check "so that the key for the menus opens the first" "$([ "$(first)" != "$shut" ] && echo yes || echo no)" yes
    escape
    bluez_do adapter
    check "and one that is put in brings it back" "$(changes "$absent")" yes
    three
    sleep 0.5

    # The processes that are gdbus itself, not the shell that ties it to mgem-shell.
    watching() { # how many processes listen for BlueZ's name
        local process count=0
        for process in /proc/[0-9]*; do
            case "$(tr '\0' ' ' 2> /dev/null < "$process/cmdline")" in
            *bin/dbus-monitor*arg0=\'org.bluez\'*|dbus-monitor*arg0=\'org.bluez\'*) count=$((count + 1)) ;;
            esac
        done 2> /dev/null
        echo "$count"
    }
    check "one process hears whether BlueZ is there" "$(watching)" 1
    kill "$bluez"
    check "BlueZ that stops takes the sign" "$(becomes "$absent")" yes
    start_bluez none; three
    check "and brings it back as it starts again" "$(becomes "$on")" yes

    # Quickshell keeps what it has, and the bar takes it up again.
    bar_parts() {
        echo "{\"barParts\": [{\"name\": \"clock\", \"zone\": \"hidden\"}$1]}" > ~/.config/mgem/settings.json
    }
    bar_parts ', {"name": "bluetooth", "zone": "hidden"}'
    check "Bluetooth hidden in the bar has no sign" "$(becomes "$absent")" yes
    bar_parts ""
    check "and shown again it has" "$(becomes "$on")" yes
    calls > /dev/null
    open_menu; type -k Return; sleep 0.5
    soon "with its devices" "Connect 1" calls
    bluez_do "set 1 Connected false"; sleep 0.5

    # Names are the devices' own: marks of a text, two alike, and a sign that turns the rest around.
    bluez_do "gone 1"; bluez_do "gone 2"; bluez_do "gone 3"
    bluez_do "device 4 <b>Bold</b>_&amp; -"
    bluez_do "device 5 Twin audio-card"
    bluez_do "device 6 Twin phone"
    printf -v odd 'Trap\xe2\x80\xaegnp'
    bluez_do "device 7 $odd computer 5"
    for number in 4 5 6 7; do bluez_do "connect $number fail"; done
    sleep 0.5; open_menu; picture names; type -k Return; sleep 0.8
    soon "a name is told as it is written" 1 grep -c "<b>Bold</b> &amp;: It could not" "$MADE_UP/notices"
    open_menu; type t; type t; type -k Return; sleep 0.8
    soon "one of two alike is told apart" 1 grep -c "Twin (00:0[0-9]): It could not" "$MADE_UP/notices"
    open_menu; choose t
    picture notices
    soon "a sign that turns the text is shown as a mark" 1 \
        grep -c $'Trap\xef\xbf\xbdgnp: It could not' "$MADE_UP/notices"
    calls > /dev/null

    # With a network too, H and L go through both signs.
    python3 -m dbusmock --system --template networkmanager > "$state/nm" 2>&1 &
    sleep 4; picture both
    bluez_do "connect 4 ok"
    menus; type -k Left; type h; sleep 0.6; type -k Down; type -k Return; sleep 0.5
    soon "H goes from the first menu to the network and on to Bluetooth" "Connect 4" calls
    bluez_do "set 4 Connected false"; sleep 0.5
    menus; type -k Right; type l; type l; sleep 0.6; type -k Down; type -k Return; sleep 0.5
    soon "and L to it after the named ones" "Connect 4" calls
    bluez_do "set 4 Connected false"; sleep 0.5
    # From Bluetooth on to the network and then the first menu, whose first line is About.
    menus; type -k Left; type h; type l; type l; sleep 0.6; type -k Down; type -k Return; sleep 1.5
    soon "and from it by L to the first menu again" 1 \
        bash -c 'hyprctl -j clients | jq "[.[] | select(.title | startswith(\"About\"))] | length"'

    # Anyone near by can fill BlueZ's list while a search is going on.
    calls > /dev/null
    bluez_do "strangers 1000"
    busy() { awk '{ print $14 + $15 }' "/proc/$shell/stat"; }
    for process in /proc/[0-9]*; do
        case "$(tr '\0' ' ' 2> /dev/null < "$process/cmdline")" in
        quickshell*apps/shell.qml*) shell=${process#/proc/} ;;
        esac
    done 2> /dev/null
    # Until it has used less than a twentieth of a second in one.
    for _ in $(seq 20); do before=$(busy); sleep 1; [ $(($(busy) - before)) -lt 5 ] && break; done
    # The network's menu is now the one beside the first.
    menus; type -k Left; type h; sleep 0.6; type -k Down; type -k Return
    soon "a thousand strangers do not hold up the bar" "Connect 4" calls
    bluez_do "set 4 Connected false"

    bar_parts ', {"name": "bluetooth", "zone": "hidden"}'
    soon "hidden, nothing is run for it" 0 watching

elif [ "$1" = trouble ]; then
    start_bluez none; shell; three; sleep 0.5
    # BlueZ says no to one that is connecting by itself, which it then is.
    bluez_do "set 1 Connected false"; bluez_do "connect 2 busy"; calls > /dev/null
    open_menu; choose K; sleep 4
    check "one that connects after BlueZ has said no is not told of" "$(notices)" 0
    bluez_do "set 2 Connected false"; bluez_do "connect 2 ok"; sleep 0.5

    # Lines that have just moved are not taken, and the menu stays.
    calls > /dev/null
    open_menu; type m
    for number in $(seq 10 17); do bluez_do "device $number Newcomer_$number phone"; sleep 0.12; done &
    coming=$!
    sleep 0.5; type -k Return; sleep 0.5
    check "lines that are moving are not taken" "$(calls)" ""
    wait "$coming"
    sleep 0.5; type -k Return; sleep 0.5
    soon "and are when they are still, in the same menu" "Connect 3" calls
    bluez_do "set 3 Connected false"; sleep 0.5

    # A device that comes and goes ten times a second.
    while :; do
        bluez_do "set 1 Connected true"; sleep 0.04; bluez_do "set 1 Connected false"; sleep 0.04
    done &
    flapping=$!
    sleep 0.5; open_menu; choose m
    soon "one that flaps holds up no other line" "Connect 3" calls
    kill "$flapping"; wait "$flapping" 2> /dev/null
    sleep 0.5; bluez_do "set 1 Connected false"; bluez_do "set 3 Connected false"; sleep 3

    # BlueZ stops while a device is being connected: there is nobody to have failed.
    told_of="$(notices)"
    bluez_do "connect 3 hang"; open_menu; choose m
    kill "$bluez"; sleep 4
    check "nothing is told of one whose BlueZ stops" "$(notices)" "$told_of"
    start_bluez none; three; sleep 1.5

    # Refused: the sign says what BlueZ says.
    on="$(end_of_bar)"; bluez_do refuse
    open_menu; choose t
    soon "a refusal is told" 1 grep -c "Bluetooth could not be turned off." "$MADE_UP/notices"
    sleep 1
    check "once" "$(grep -c "could not be turned" "$MADE_UP/notices")" 1
    check "and the sign stays" "$(end_of_bar)" "$on"

    windows() { hyprctl -j clients | jq '[.[] | select(.class == "mgem-bluetooth")] | length'; }
    for _ in 1 2; do PATH="${PATH#"$MADE_UP/bin:"}" /mgem/bin/mgem-bluetooth >> "$state/window" 2>&1 & sleep 2.5; done
    check "a second start brings the window forward" "$(windows)" 1
    hyprctl -j clients | jq '.[] | select(.class == "mgem-bluetooth") | .pid' | xargs -r kill

elif [ "$1" = looks ]; then
    # Nothing is checked: the pictures are to be looked at.
    echo '{"dark": true}' > ~/.config/mgem/settings.json
    start_bluez none; shell; three
    bluez_do "set 1 Connected true"; sleep 1
    picture dark-bar; open_menu; picture dark; escape
    echo '{"barFontSize": 24, "fontSize": 24}' > ~/.config/mgem/settings.json
    sleep 1.5; open_menu; picture large; escape
    echo '{}' > ~/.config/mgem/settings.json
    for number in $(seq 10 40); do bluez_do "device $number Device_$number -"; done
    hyprctl eval 'hl.monitor({ output = "", mode = "800x600", position = "auto", scale = 1 })' > /dev/null
    sleep 2; open_menu; picture small; type -k End; picture small-end; escape
    hyprctl eval 'hl.monitor({ output = "", mode = "1920x1080", position = "auto", scale = 1.5 })' > /dev/null
    sleep 2; open_menu; picture scale; escape
else
    echo "bluetooth_menu.sh menu|trouble|devices|looks"; exit 2
fi
cp "$MADE_UP/log" "/mgem/.project/tools/check/tmp-btmenu-$1.log"
cp "$MADE_UP/notices" "/mgem/.project/tools/check/tmp-btmenu-$1.notices"
exit "$failed"
