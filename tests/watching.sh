#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that no change of a watched file is missed, however quickly it follows the one before.
# A program empties a file before it writes it, so each round is two changes. Runs in
# "dev run", without a session.
set -uo pipefail
[ -e /run/.containerenv ] || { echo "This is for the container." >&2; exit 2; }
export HOME="$(mktemp -d)" QT_QPA_PLATFORM=offscreen
unset XDG_CONFIG_HOME
mkdir -p "$HOME/.config/mgem" "$HOME/show" "$HOME/.local/share/mgem"
ln -s /mgem/themes "$HOME/.local/share/mgem/themes"
file="$HOME/.config/mgem/settings.json"
cat > "$HOME/show/shell.qml" <<'QML'
import Quickshell
import Mgem.Settings
Scope {
    Settings { onValuesChanged: console.warn("delay " + values.repeatDelay) }
}
QML
quickshell --path "$HOME/show/shell.qml" > "$HOME/log" 2>&1 &
shell=$!
sleep 2
# Only on a busy computer does the time between two steps grow long enough.
for _ in $(seq $(($(nproc) * 2))); do timeout 60 sh -c 'while :; do :; done' & done
python3 -I - "$file" "$HOME/log" <<'PY'
import re
import sys
import time

file, log = sys.argv[1:]
missed = 0
for number in range(400):
    wanted = 200 + number
    # The time between the two is what matters, so it goes from nothing to 4 ms.
    open(file, "w").close()
    time.sleep(number % 40 / 10000)
    with open(file, "w") as out:
        out.write('{"repeatDelay": %d}' % wanted)
    end = time.monotonic() + 3
    while time.monotonic() < end:
        if (re.findall(r"delay (\d+)", open(log).read()) or [""])[-1] == str(wanted):
            break
        time.sleep(0.005)
    else:
        missed += 1
print(f"FAIL {missed} of 400 changes were missed" if missed else "PASS every change is followed")
sys.exit(missed > 0)
PY
failed=$?
kill $(jobs -p) 2> /dev/null
exit "$failed"
