# SPDX-License-Identifier: GPL-3.0-or-later
#
# For the tests that need services of the system, which a container has not: a bus in the
# place of the system's, with made_up_polkit.py on it, and an mgem-shell that knows of them.
# "state" is the folder in which they are told what to do and tell what was done.
state="$(mktemp -d)"

told() { # what the made-up polkit told since the last time, once it has told the last word given
    for _ in $(seq 30); do tail -n 1 "$state/told" 2> /dev/null | grep -q "^$1" && break; sleep 0.1; done
    paste -sd, "$state/told" 2> /dev/null; rm -f "$state/told"
}

dbus-daemon --session --nofork --print-address=3 3> "$state/address" > "$state/bus.log" 2>&1 &
for _ in $(seq 30); do [ -s "$state/address" ] && break; sleep 0.1; done
DBUS_SYSTEM_BUS_ADDRESS="$(cat "$state/address")"
export DBUS_SYSTEM_BUS_ADDRESS
# polkit wants to know the login that the prompt belongs to, and a container has none.
echo 'int sd_pid_get_session(int pid, char **name) { extern char *strdup(const char *); *name = strdup("1"); return 0; }' \
    | gcc -shared -fPIC -x c -o "$state/login.so" - || exit 2
/mgem/tests/made_up_polkit.py "$state" > "$state/polkit.log" 2>&1 &

# The session's own mgem-shell knows nothing of it.
for process in /proc/[0-9]*; do
    case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in *bin/mgem-shell*) kill "${process#/proc/}" ;; esac
done
for process in /proc/[0-9]*; do
    case "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" in quickshell*apps/shell.qml*) kill "${process#/proc/}" ;; esac
done
sleep 0.5
LD_PRELOAD="$state/login.so" mgem-shell > "$state/shell.log" 2>&1 &
