#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that the settings reach the profiles of Firefox and Ladybird at once, and that
# the Control Panel has them. Runs inside a session, started by "dev session".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
settings() { mkdir -p ~/.config/mgem; echo "$1" > ~/.config/mgem/settings.json; sleep 1.5; }
base=~/.config/mozilla/firefox
bird=~/.config/Ladybird/Profiles/default
mkdir -p $base/one $bird
draws() { jq -c '.configVariables."ui.window.use_client_side_decorations"' $bird/Settings.json; }
theme() { jq -r .appearance.colorTheme $bird/Settings.json; }
# Whether the shell starts the program that tells the browsers, in three seconds.
telling() {
    local end=$((SECONDS + 3)) process
    while [ $SECONDS -lt $end ]; do
        for process in /proc/[0-9]*; do
            if tr '\0' ' ' < "$process/cmdline" 2> /dev/null | grep -q '^/usr/bin/python3 -I .*/browsers\.py '; then
                echo still; return
            fi
        done
    done
}
# The shell as at the next login. What it writes meanwhile, if only for a moment, is seen by its new file.
login() {
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' < "$process/cmdline" 2> /dev/null | grep -q '^quickshell.*apps/shell.qml'; then kill "${process#/proc/}"; fi
    done
    sleep 0.5; touch -d '1 hour ago' $base/one
    hyprctl eval 'hl.exec_cmd("mgem-shell")' > /dev/null; sleep 3
}
printf '[Profile0]\nIsRelative=1\nPath=one\n' > $base/profiles.ini
login
# The shell can take longer than that to start on a busy machine.
for _ in $(seq 50); do [ -e $base/one/user.js ] && break; sleep 0.2; done; sleep 1
check "it is told once and then left alone" "$(telling)" ""
check "MGEM's when nothing was chosen" "$(cat $base/one/user.js)" 'user_pref("browser.tabs.inTitlebar", 0); // MGEM'
settings '{"browserTitle": false}'
check "its own again" "$(ls -A $base/one)" ""
check "and Ladybird's" "$(draws)" true
check "which has the theme's colours all the same" "$(theme)" harbor
settings '{"browserTitle": false, "theme": "clay"}'
check "they follow the theme" "$(theme)" copper
check "they are told once and then left alone" "$(telling)" ""
settings '{"browserTitle": false, "theme": "mono", "accentColour": "#d6336c"}'
check "and the accent" "$(theme)" cherry
settings '{"browserTitle": false, "dark": true}'
check "in dark mode too" "$(theme)" harbor
settings '{"browserTitle": false, "browserColours": false}'
check "Ladybird's own colours when that is chosen" "$(theme)" neutral
settings '{"browserTitle": true}'
check "MGEM's for Ladybird" "$(draws)" false
settings '{"browserTitle": false}'
login
check "also at the next login, without a moment of ours" "$(ls -A $base/one)$(find $base/one -mmin -30)" ""
echo '{ }' > ~/.config/mgem/settings.json; sleep 1.5; rm -f $base/one/user.js
login
check "a new profile has MGEM's from the next login" "$(cat $base/one/user.js)" 'user_pref("browser.tabs.inTitlebar", 0); // MGEM'
mgem-control > /dev/null 2>&1 & sleep 1.5
point 700 400; outer pointer scroll 500; sleep 0.8
grim /mgem/.project/tools/check/tmp/browsers.png
exit "$failed"
