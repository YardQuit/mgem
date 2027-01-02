#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that what mgem-shell starts to follow the system ends with it: such a program left behind keeps the
# login session from closing after logout. Runs inside a session, started by "dev session":
#   dev session x.png /mgem/tests/watchers.sh
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# The numbers of the processes whose command line is like the pattern.
running() {
    for process in /proc/[0-9]*; do
        [[ "$({ tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null)" != $1 ]] || echo "${process#/proc/}"
    done
}
watches='@(|/usr/bin/)@(gdbus monitor|dbus-monitor) --system*'
# Gives the number of monitors once it is this many, or what it is after three seconds.
monitors() {
    for _ in $(seq 30); do [ "$(running "$watches" | wc -l)" = "$1" ] && break; sleep 0.1; done
    running "$watches" | wc -l
}

# A bus in the place of the system's, so that there is something to follow.
. /mgem/tests/made_up_system.sh
# The fourth hears from the bus whether BlueZ is there: to follow BlueZ's own name would start it.
check "logind, NetworkManager, the drives and whether BlueZ is there are followed" "$(monitors 4)" 4
# The script that starts the shell again, then the shell as at a logout: it is given no chance to tidy up.
kill $(running '*bin/mgem-shell*')
kill -KILL $(running 'quickshell*apps/shell.qml*')
check "and no longer once the shell is gone" "$(monitors 0)" 0
exit "$failed"
