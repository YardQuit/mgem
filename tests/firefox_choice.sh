#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that the setting reaches Firefox's profile at once, and that
# the Control Panel has it. Runs inside a session, started by "dev session".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes settings, so it runs only in the container." >&2; exit 2; }
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
settings() { mkdir -p ~/.config/mgem; echo "$1" > ~/.config/mgem/settings.json; sleep 1.5; }
base=~/.config/mozilla/firefox
mkdir -p $base/one
printf '[Profile0]\nIsRelative=1\nPath=one\n' > $base/profiles.ini
settings '{"firefoxTitle": true}'
check "MGEM's" "$(cat $base/one/user.js)" 'user_pref("browser.tabs.inTitlebar", 0); // MGEM'
settings '{"firefoxTitle": false}'
check "its own again" "$(ls -A $base/one)" ""
mgem-control > /dev/null 2>&1 & sleep 1.5
point 700 400; outer pointer scroll 500; sleep 0.8
grim /mgem/.project/tools/check/tmp-firefox.png
exit "$failed"
