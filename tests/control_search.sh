#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that a setting is found by typing in the Control Panel, and can be
# changed from there with the keyboard. Runs inside a session on a screen of 1280 x 720 at scale 1,
# started by "dev session", which gives it "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes settings, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-search-$1.png" 2> /dev/null; }
windows() { hyprctl -j clients | jq length; }
setting() { jq -c ".$1" ~/.config/mgem/settings.json 2> /dev/null; }

mgem-control > /dev/null 2>&1 & sleep 2.5
picture start
type "hover"; picture found
type -k Return; sleep 0.3; picture there
type -k Tab -k space; sleep 0.5
check "the setting that was found takes the keyboard" "$(setting clickFocus)" false
type -M ctrl f -m ctrl; type "week"
type -k Down -k Down -k Return; sleep 0.3; picture week
type -M ctrl f -m ctrl; type "nothing like it"; picture nothing
type -k Escape; sleep 0.3
check "Escape ends the search and not the panel" "$(windows)" 1
type -k Escape; sleep 0.5
check "and then the panel" "$(windows)" 0
exit "$failed"
