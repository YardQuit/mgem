#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks when bin/mgem-shell starts Quickshell again, with and without applets. Quickshell, Hyprland and the
# clock are stand-ins, and the home folder is made up. Needs no screen: "dev run tests/restart.sh".
set -uo pipefail
[ -e /run/.containerenv ] || { echo "This runs only in a container." >&2; exit 2; }
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export WORK HOME="$WORK" XDG_RUNTIME_DIR="$WORK" PATH="$WORK/bin:$(cd "$(dirname "$0")/.." && pwd)/bin:$PATH"
unset XDG_DATA_HOME MGEM_SHELL_PLAIN
failed=0

mkdir "$WORK/bin"
# Takes a line of the plan: after how many seconds it ends, with what code, and whether for a reload. After
# the last it is told to stop.
cat > "$WORK/bin/quickshell" <<'SH'
#!/bin/sh
read -r seconds code reload < "$WORK/plan" || { seconds=0; code=143; }
sed -i 1d "$WORK/plan"
echo "$([ -n "${MGEM_SHELL_PLAIN:-}" ] && echo plain || echo applets)" >> "$WORK/starts"
sleep "$seconds"
[ -z "$reload" ] || touch "$XDG_RUNTIME_DIR/mgem-shell-leaves"
exit "$code"
SH
printf '#!/bin/sh\necho $(($(cat "$WORK/clock") + $1)) > "$WORK/clock"\n' > "$WORK/bin/sleep"
printf '#!/bin/sh\ncat "$WORK/clock"\n' > "$WORK/bin/date"
printf '#!/bin/sh\n' > "$WORK/bin/logger"
# With a file called late, a reload asks for a new start just after the shell has looked for that.
cat > "$WORK/bin/hyprctl" <<'SH'
#!/bin/sh
[ "$*" != "-j version" ] || [ ! -e "$WORK/late" ] || { rm "$WORK/late"; kill -USR1 "$PPID"; }
SH
chmod +x "$WORK"/bin/*

starts() { # the plan; prints how each start was, the last one being told to stop
    printf '%s\n' "$@" > "$WORK/plan"
    echo 1000 > "$WORK/clock"; rm -f "$WORK/starts"
    timeout 20 mgem-shell
    paste -sd ' ' "$WORK/starts"
}
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

check "three quick crashes are too many for the applets" "$(starts "1 1" "1 1" "1 1")" "applets applets applets plain"
check "so are three that take a little longer" "$(starts "21 1" "21 1" "21 1")" "applets applets applets plain"
check "one now and then is not" "$(starts "3000 1" "3000 1" "3000 1" "3000 1")" "applets applets applets applets applets"
check "a reload tries the applets again" "$(starts "1 1" "1 1" "1 1" "1 12 reload" "1 1")" "applets applets applets plain applets applets"
check "many reloads in a row are no crashes" "$(starts "1 12 reload" "1 12 reload" "1 12 reload" "1 12 reload")" \
    "applets applets applets applets applets"
check "an applet that ends it with the same code is a crash" "$(starts "1 12" "1 12" "1 12" "1 12")" \
    "applets applets applets plain plain"
touch "$WORK/late"
check "told to stop, it stops, also after a late signal" "$(starts "1 1" "100 143" "100 143")" "applets applets"
exit "$failed"
