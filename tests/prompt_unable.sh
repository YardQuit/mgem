#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that the shell says so when it cannot ask for passwords. Run by "dev root", as the root
# of a container that is thrown away: it puts programs in the place of mgem-polkit-agent.
set -uo pipefail
[ -e /run/.containerenv ] || { echo "This is for the container: it writes to /usr/libexec." >&2; exit 2; }
agent=/usr/libexec/mgem-polkit-agent
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# A type of the module's own, and the prompt around it needs a compositor.
mkdir /tmp/shell && cp /mgem/qml/Mgem/Shell/PolkitRequests.qml /tmp/shell/ || exit 2
cat > /tmp/shell/shell.qml <<'Q'
import Quickshell

ShellRoot {
    PolkitRequests { onUnable: console.warn("unable") }
}
Q
# How often it is said while the shell runs for so many seconds.
told() {
    XDG_RUNTIME_DIR="$(mktemp -d)" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH=/mgem/qml \
        timeout "$1" quickshell --path /tmp/shell/shell.qml > /tmp/shell.log 2>&1
    grep -c unable /tmp/shell.log
}

check "a program that is missing is told of, once" "$(told 5)" 1
printf '#!/bin/sh\necho started >> /tmp/starts\nexit 1\n' > "$agent"; chmod +x "$agent"
check "one that ends each time as well" "$(told 14)" 1
check "after it was tried four times" "$(wc -l < /tmp/starts)" 4
printf '#!/bin/sh\nexit 3\n' > "$agent"
check "one that finds no system bus is not, since nobody can ask then" "$(told 9)" 0
printf '#!/bin/sh\necho "$GOTRACEBACK" > /tmp/traceback\nexec cat\n' > "$agent"
check "one that runs is not" "$(told 5)" 0
check "and writes nothing of its memory down in a crash" "$(cat /tmp/traceback)" none
[ "$failed" = 0 ] || tail -n 20 /tmp/shell.log
exit "$failed"
