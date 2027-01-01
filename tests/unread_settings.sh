#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that a program is dressed as usual, to the end, when it starts and the settings cannot be read. Runs in
# "dev run", without a session.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi; }
export HOME="$(mktemp -d)" QT_QPA_PLATFORM=offscreen LC_ALL=C.UTF-8 MGEM_SYSTEM_REGION=sv_SE.UTF-8
unset XDG_CONFIG_HOME
folder="$HOME/.config/mgem" file="$HOME/.config/mgem/settings.json"
mkdir -p "$folder" "$HOME/show" "$HOME/.local/share/mgem"
ln -s /mgem/themes "$HOME/.local/share/mgem/themes"
cat > "$HOME/show/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Mgem.Region
import Mgem.Settings
import Mgem.Toolkit
Scope {
    // Nothing here is as usual, so that what is left out is seen. It comes before the settings are read.
    readonly property bool before: {
        Theme.paper = Theme.error = Theme.warning = "#010203";
        Theme.fontFamily = "None";
        Theme.fontSize = Theme.corner = 99;
        return true;
    }
    Settings { id: settings }
    Timer {
        interval: 1
        running: true
        onTriggered: {
            console.info("dressed", Format.region, Theme.fontFamily === settings.values.font, Theme.fontSize === settings.values.fontSize,
                Theme.corner === settings.values.corners, Theme.paper, Theme.error, Theme.warning);
            Qt.quit();
        }
    }
}
QML
# What a program has on that starts now, and the errors it tells of.
dressed() {
    timeout 20 quickshell --path "$HOME/show/shell.qml" > "$HOME/log" 2>&1
    grep -o 'dressed .*' "$HOME/log"
    grep 'Error' "$HOME/log"
}
echo '{}' > "$file"
usual="$(dressed)"
check "with settings that say nothing" "${usual%% \#*}" "dressed sv_SE.UTF-8 true true true"
rm "$file"; check "without a file" "$(dressed)" "$usual"
: > "$file"; check "an empty file" "$(dressed)" "$usual"
echo '{"dark": true' > "$file"; check "a bracket is missing" "$(dressed)" "$usual"
echo '{"dark": true}' > "$file"; chmod 000 "$file"; check "a file that cannot be opened" "$(dressed)" "$usual"
chmod 000 "$folder"; check "a folder that cannot be opened" "$(dressed)" "$usual"
chmod 755 "$folder"; rm -f "$file"; mkdir "$file"; check "a folder in its place" "$(dressed)" "$usual"
rm -r "$folder"; check "without the folder" "$(dressed)" "$usual"
exit "$failed"
