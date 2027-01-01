#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that a setting is found by typing in the Control Panel, and can be
# changed from there with the keyboard. Runs inside a session on a screen of 1280 x 720 at scale 1,
# started by "dev session", which gives it "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-search-$1.png" 2> /dev/null; }
# What is drawn where the button beside "Save" stands, which reads "Close" or "Cancel".
beside_save() {
    local x y width height
    read -r x y width height < <(hyprctl -j clients | jq -r '.[0] | .at + .size | join(" ")')
    grim -g "$((x + width - 200)),$((y + height - 45)) 95x32" -t ppm - | sha256sum
}
windows() { hyprctl -j clients | jq length; }
setting() { jq -c ".$1" ~/.config/mgem/settings.json 2> /dev/null; }

mgem-control > /dev/null 2>&1 & sleep 2.5
picture start
type "hover"; picture found
type -k Return; sleep 0.3; picture there
untouched="$(beside_save)"
type -k Tab -k space; sleep 0.8
check "the setting that was found takes the keyboard" "$(setting clickFocus)" false
check "with something to take back, Close reads Cancel" "$([ "$(beside_save)" != "$untouched" ] && echo other)" other
type -M ctrl f -m ctrl; type "week"
type -k Down -k Down -k Return; sleep 0.3; picture week
type -M ctrl f -m ctrl; type "nothing like it"; picture nothing
type -k Escape; sleep 0.3
check "Escape ends the search and not the panel" "$(windows)" 1
type -k Escape; sleep 0.5
check "and then the panel" "$(windows)" 0
exit "$failed"
