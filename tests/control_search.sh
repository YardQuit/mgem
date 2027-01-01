#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that a setting is found by typing in the Control Panel, and can be
# changed from there with the keyboard. Runs inside a session on a screen of 1280 x 720 at scale 1,
# started by "dev session", which gives it "type", "point" and "click".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-search-$1.png" 2> /dev/null; }
# What is drawn where the button beside "Save" begins when it reads "Cancel", which is longer than "Close".
beside_save() {
    local x y width height
    read -r x y width height < <(hyprctl -j clients | jq -r '.[0] | .at + .size | join(" ")')
    grim -g "$((x + width - 195)),$((y + height - 45)) 11x32" -t ppm - | sha256sum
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
read -r x y width height < <(hyprctl -j clients | jq -r '.[0] | .at + .size | join(" ")')
point $((x + width - 60)) $((y + height - 30)); click; sleep 0.8
check "Save keeps it and leaves the panel open" "$(windows) $(setting clickFocus)" "1 false"
check "with nothing to take back any more" "$([ "$(beside_save)" = "$untouched" ] && echo Close)" Close
type -M ctrl f -m ctrl; type "hover" -k Return -s 300 -k space; sleep 0.8
check "and it goes on from there" "$(setting clickFocus)" true
type -M ctrl f -m ctrl; type "week"
type -k Down -k Down -k Return; sleep 0.3; picture week
type -M ctrl f -m ctrl; type "nothing like it"; picture nothing
type -k Escape; sleep 0.3
check "Escape ends the search and not the panel" "$(windows)" 1
type -k Escape; sleep 0.5
check "and then the panel" "$(windows)" 0
check "which goes back to what was saved last" "$(setting clickFocus)" false
exit "$failed"
