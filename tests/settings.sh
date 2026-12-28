#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that Hyprland does what the Control Panel's pages say.
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point" and "click". The settings are the container's own.
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes settings, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
option() { hyprctl -j getoption "$1" | jq -r 'del(.option, .set) | to_entries[0].value'; }
active() { hyprctl -j activewindow | jq -r .title; }
# Hyprland looks for the window under the pointer at the movement after a jump.
hover() { point "$1" "$2"; outer pointer move 2 0; outer pointer move 2 0; sleep 0.3; }
settings() { echo "$1" > ~/.config/mgem/settings.json; sleep 1; }

settings '{}'
check "the usual values" "$(option input:follow_mouse) $(option input:repeat_delay) $(option decoration:dim_inactive)" "2 600 false"

mkdir -p ~/one ~/two
mgem mode grid > /dev/null
mgem-files ~/one > /dev/null 2>&1 & sleep 1.5
mgem-files ~/two > /dev/null 2>&1 & sleep 1.5
settings '{"clickFocus": false}'
hover 300 400; left="$(active)"
hover 1000 400; right="$(active)"
check "the focus follows the pointer where that is chosen" "$([ "$left" != "$right" ] && echo yes)" yes

settings '{}'
hover 300 400
check "it stays until a click" "$(active)" "$right"
click; sleep 0.3
check "and goes to the window that is clicked" "$(active)" "$left"
point 30 14; click; sleep 0.4; point 700 600; click; sleep 0.3
check "a menu leaves it where it was" "$(active)" "$left"

settings '{"dimOthers": 30, "pointerSpeed": -5, "pointerAcceleration": false, "leftHanded": true, "hidePointer": 5,
    "hidePointerTyping": true, "mouseNatural": true, "padNatural": false, "padTap": false, "padDrag": false,
    "padDragLock": true, "padOffTyping": false, "repeatDelay": 300, "repeatRate": 40}'
check "windows" "$(option decoration:dim_inactive) $(option decoration:dim_strength | cut -c1-3)" "true 0.3"
check "pointer" "$(for name in input:sensitivity input:accel_profile input:left_handed cursor:inactive_timeout \
    cursor:hide_on_key_press input:natural_scroll; do option $name; done | sed 's/\.\([0-9]*[1-9]\)*0*$/.\1/; s/\.$//' | xargs)" "-0.5 flat true 5 true true"
check "touchpad" "$(for name in natural_scroll tap_to_click tap_and_drag drag_lock disable_while_typing; do
    option input:touchpad:$name; done | xargs)" "false false false 2 false"
check "keyboard" "$(option input:repeat_delay) $(option input:repeat_rate)" "300 40"
settings '{"layouts": "no,us(altgr-intl)", "capsLock": "caps:escape"}'
check "layouts" "$(option input:kb_layout) $(option input:kb_variant) $(option input:kb_options)" \
    "no,us ,altgr-intl caps:escape,grp:alt_shift_toggle"
check "no mistakes in the config" "$(hyprctl configerrors | tr -d '\n')" ""

settings '{}'
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.4
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.4
mgem-control > /dev/null 2>&1 & sleep 1.5
read -r x y < <(hyprctl -j clients | jq -r '.[0].at | "\(.[0]) \(.[1])"')
for page in 0 1 2 3 4; do
    point $((x + 70)) $((y + 58 + page * 36)); click; sleep 0.4; grim /tmp/page$page.png
done
point $((x + 70)) $((y + 58 + 36)); click; sleep 0.3
point $((x + 385)) $((y + 130)); click; sleep 0.6; grim /tmp/layouts.png
type swedish; type -k Return; sleep 1
check "a layout is added from the list" "$(jq -r .layouts ~/.config/mgem/settings.json)" "us,se"
grim /tmp/page3.png
exit "$failed"
