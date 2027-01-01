# SPDX-License-Identifier: GPL-3.0-or-later
#
# For the tests that need services of the system, which a container has not: a bus in the
# place of the system's, with made_up_polkit.py on it, and an mgem-shell that knows of them.
# "state" is the folder in which they are told what to do and tell what was done.
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
state="$(mktemp -d)"

told() { # what the made-up polkit told since the last time, once it has told the last word given
    for _ in $(seq 30); do tail -n 1 "$state/told" 2> /dev/null | grep -q "^$1" && break; sleep 0.1; done
    paste -sd, "$state/told" 2> /dev/null; rm -f "$state/told"
}

# Writes a line to whatever asks the system's services for a window, as any program of the same person can.
intrude() {
    local process
    for process in /proc/[0-9]*; do
        case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in
        *System/bus.py* | */mgem-change*) timeout 1 sh -c 'echo "$1" > "$2/fd/0"' sh "$1" "$process" 2> /dev/null ;;
        esac
    done
}
# How often a password was asked for since the last time.
passwords() { cat "$state/asked" 2> /dev/null | wc -l; rm -f "$state/asked"; }
at_change() { cat /proc/[0-9]*/comm 2> /dev/null | grep -cx mgem-change; }

dbus-daemon --session --nofork --print-address=3 3> "$state/address" > "$state/bus.log" 2>&1 &
for _ in $(seq 30); do [ -s "$state/address" ] && break; sleep 0.1; done
DBUS_SYSTEM_BUS_ADDRESS="$(cat "$state/address")"
export DBUS_SYSTEM_BUS_ADDRESS
/mgem/tests/made_up_polkit.py "$state" > "$state/polkit.log" 2>&1 &

# The session's own mgem-shell knows nothing of it.
for process in /proc/[0-9]*; do
    case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in *bin/mgem-shell*) kill "${process#/proc/}" ;; esac
done
for process in /proc/[0-9]*; do
    case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in quickshell*apps/shell.qml*) kill "${process#/proc/}" ;; esac
done
sleep 0.5
mgem-shell > "$state/shell.log" 2>&1 &

# MGEM keeps the question for a password out of pictures, with all that is under its layer. The tests look at both in
# pictures. recording.sh and screenshot.sh check that it is kept out.
hyprctl eval "hl.layer_rule({ name = 'password-unseen', match = { namespace = '^mgem-password$' },
    no_screen_share = false })" > /dev/null
