#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Counts in a real MGEM session what is drawn while nobody does anything: the pictures that Hyprland makes of the
# screen and those that MGEM's programs hand to it. A screen that rests gets none, save where something on it
# changes. Runs inside a session started with FRAMES=1, which makes Hyprland say what it draws:
#   rest.sh shell      the menu bar with its parts and the clock, and with seconds. The battery is made up
#   rest.sh titles     the menu bar while a program changes its title fifty times a second
#   rest.sh boxes      the box that starts programs and the Control Panel
#   rest.sh lock       the lock screen
#   rest.sh terminal   mgem-terminal with its cursor, in "terminal/dev session"
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
grep -q 'wl_surface' /tmp/hyprland.log || { echo "Start the session with FRAMES=1." >&2; exit 2; }

: > /tmp/shell.log > /tmp/lock.log > /tmp/terminal.log
drawn() { grep -cE 'wl_surface[#@][0-9]+\.commit' "$1"; }
# Counts for ten seconds what is drawn and says so. With $3, fails where the screen is drawn more often than that.
rest() { # what, the program's log, the most pictures
    local screen program
    screen=$(drawn /tmp/hyprland.log); program=$(drawn "$2")
    sleep 10
    screen=$(($(drawn /tmp/hyprland.log) - screen)); program=$(($(drawn "$2") - program))
    echo "FRAMES $1: $screen of the screen, $program of the program, in 10 s"
    [ -z "${3:-}" ] && return
    if [ "$screen" -le "$3" ] && [ "$program" -le "$3" ]; then echo "PASS $1 rests"; else
        echo "FAIL $1 rests: more than $3"; failed=1; fi
}
started() { # that the program has drawn at all, so that a count of none says something
    if [ "$(drawn "$2")" -gt 0 ]; then echo "PASS $1 is there"; else echo "FAIL $1 is there"; failed=1; fi
}
end_shell() {
    local process
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' 2>/dev/null < "$process/cmdline" | grep -qE 'bin/mgem-shell|apps/shell.qml'; then
            kill -KILL "${process#/proc/}" 2>/dev/null
        fi
    done
    sleep 0.5
}
start_shell() { # what more its environment is to have
    end_shell
    hyprctl eval "hl.exec_cmd('env WAYLAND_DEBUG=client ${1:-} mgem-shell > /tmp/shell.log 2>&1')" > /dev/null
    sleep 8
    hyprctl dismissnotify > /dev/null # Hyprland's own, which move until they are gone
}
# The screens do not go dark by themselves meanwhile.
settings() { echo "{\"mainsDim\": 0, \"mainsOff\": 0, \"lockAfter\": 0, \"sleepLocks\": false$1}" > ~/.config/mgem/settings.json; }

settings ""
check_config() { check=$(hyprctl getoption debug:vfr | grep -c 'int: 1\|bool: true'); }
check_config
if [ "$check" = 1 ]; then echo "PASS Hyprland draws only what changed"; else echo "FAIL Hyprland draws all the time"; failed=1; fi
# As many parts in the bar as a session can have: a battery, two keyboard layouts, the sign that the computer is
# kept awake and an applet.
with=""
if [ "${1:-}" = shell ]; then
    . /mgem/tests/made_up_upower.sh
    upower_start
    device=/org/freedesktop/UPower/devices/DisplayDevice
    mock() { busctl --address="$upower_bus" call org.freedesktop.UPower "$device" org.freedesktop.DBus.Mock "$@" > /dev/null; }
    mock AddProperty ssv org.freedesktop.UPower.Device PowerSupply b true
    mock UpdateProperties 'sa{sv}' org.freedesktop.UPower.Device 3 Type u 2 Percentage d 63 IsPresent b true
    printf '%s' "$HYPRLAND_INSTANCE_SIGNATURE" > "$XDG_RUNTIME_DIR/mgem-awake"
    settings ', "layouts": "us,se"'
    with="DBUS_SYSTEM_BUS_ADDRESS=$upower_bus MGEM_APPLETS=/mgem/tests/applets"
fi
start_shell "$with"
started "the menu bar" /tmp/shell.log

case "${1:-}" in
    shell)
        grim -g "0,0 1280x40" /mgem/dist/rest-bar.png
        rest "the menu bar and the clock" /tmp/shell.log 2
        settings ', "layouts": "us,se", "clockSeconds": true'; sleep 3
        rest "the clock with seconds" /tmp/shell.log
        upower_end
        ;;
    titles)
        hyprctl eval "hl.exec_cmd([[kitty sh -c 'while :; do printf \"\\\\033]2;busy \$((n += 1))\\\\007\"; sleep 0.02; done']])" > /dev/null
        sleep 4
        title() { hyprctl -j clients | jq -r '.[0].title'; }
        logs() { du -bs "$XDG_RUNTIME_DIR/quickshell" | cut -f1; }
        first=$(title); before=$(drawn /tmp/shell.log); size=$(logs)
        sleep 10
        if [ "$(title)" != "$first" ]; then echo "PASS the title changes"; else echo "FAIL the title changes"; failed=1; fi
        pictures=$(($(drawn /tmp/shell.log) - before)); grown=$(($(logs) - size))
        if [ "$pictures" -le 2 ]; then echo "PASS the menu bar rests"; else
            echo "FAIL the menu bar rests: $pictures pictures in 10 s"; failed=1; fi
        if [ "$grown" -lt 2000 ]; then echo "PASS nothing is written of it"; else
            echo "FAIL nothing is written of it: $grown bytes in 10 s"; failed=1; fi
        ;;
    boxes)
        quickshell ipc --path /usr/share/mgem/apps/shell.qml call launcher toggle > /dev/null 2>&1; sleep 20
        rest "the box that starts programs, after a while" /tmp/shell.log 2
        type -k Escape
        env WAYLAND_DEBUG=client mgem-control > /tmp/terminal.log 2>&1 &
        sleep 20 # the cursor in its search box blinks for 15
        started "the Control Panel" /tmp/terminal.log
        rest "the Control Panel after a while" /tmp/terminal.log 2
        ;;
    lock)
        # Not by mgem-lock, which starts it with its output thrown away.
        env WAYLAND_DEBUG=client quickshell --path /usr/share/mgem/apps/lock.qml > /tmp/lock.log 2>&1 &
        sleep 5
        started "the lock screen" /tmp/lock.log
        check_locked=$(hyprctl -j locked | jq -r .locked)
        [ "$check_locked" = true ] || { echo "FAIL the screen is locked"; failed=1; }
        rest "the lock screen just locked" /tmp/lock.log
        sleep 8
        rest "the lock screen after a while" /tmp/lock.log 2
        type a; sleep 1
        rest "the lock screen with something typed" /tmp/lock.log
        # What was typed goes after 30 seconds, and the cursor blinks again for 15.
        sleep 36
        rest "the lock screen long after typing" /tmp/lock.log 2
        ;;
    terminal)
        env WAYLAND_DEBUG=client mgem-terminal > /tmp/terminal.log 2>&1 &
        sleep 5
        started "the terminal" /tmp/terminal.log
        rest "the terminal with a cursor that was just used" /tmp/terminal.log
        sleep 12
        rest "the terminal after a while" /tmp/terminal.log 2
        ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
