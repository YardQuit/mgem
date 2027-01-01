#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that a program is dressed as usual, to the end, when it starts and the settings cannot be read, that a
# settings file that is there and cannot be read is never written over, and that a change that the disk has no room
# for is told of. Runs in "dev run", without a session.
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

# A program that saves a setting, and one that goes back to what it saw before, as Cancel does.
cat > "$HOME/show/save.qml" <<'QML'
import QtQuick
import Quickshell
import Mgem.Settings
Scope {
    Settings { id: settings }
    Timer {
        interval: 1
        running: true
        onTriggered: {
            if (Quickshell.env("BACK") === "1")
                settings.restore('{"gap": 7}', ["gap"]);
            else
                console.info("told " + settings.save({ corners: 3 }));
            Qt.quit();
        }
    }
}
QML
saves() { timeout 20 quickshell --no-color --path "$HOME/show/save.qml" 2>&1 | sed -n 's/.*INFO qml: told //p'; }
mkdir -p "$folder"
# One that can be written and not read looks empty.
echo '{"gap": 4}' > "$file"; chmod 200 "$file"
check "a file that cannot be read is told of" "$(saves)" "$file is left as it is, as it cannot be read."
BACK=1 saves
chmod 600 "$file"; check "and never written over, also not by going back" "$(cat "$file")" '{"gap": 4}'
chmod 000 "$file"; check "nor one that is closed" "$(saves)" "$file is left as it is, as it cannot be read."
rm -f "$file"; mkfifo "$file"
check "a pipe is told of" "$(saves)" "$file is left as it is, as it is no ordinary file."
check "and stays" "$([ -p "$file" ] && echo pipe)" pipe
rm "$file"; check "without a file it is made" "$(saves)$(tr -d ' \n' < "$file")" '{"corners":3}'

# With no room for a single byte, as on a full disk: writing fails only at the end, and that is not signalled.
full() { (trap '' XFSZ; ulimit -f 0; "$@"); }
echo '{"gap": 4}' > "$file"
check "a change without room is told of" "$(full saves)" "$file cannot be written, so nothing is changed."
BACK=1 full saves
check "and the file stays as it was" "$(cat "$file")" '{"gap": 4}'
rm "$file"
check "also where there is no file yet" "$(full saves)" "$file cannot be written, so nothing is changed."
echo '{"corners": 3}' > "$file"
full saves > "$HOME/told" 2>&1
check "what is in the file already needs no room" "$(cat "$HOME/told" 2> /dev/null)" ""
exit "$failed"
