#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks which window gets what is typed while the pointer is over the desktop. Runs
# inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click", "double" and "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This types into windows, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
active() { hyprctl -j activewindow | jq -r .title; }
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
# Types and tells what reached the terminal.
typed() { : > /tmp/keys; type abc; cat /tmp/keys; }

# An empty part of the desktop, beside the terminal.
point 1200 650
kitty --title terminal sh -c 'stty -icanon -echo; cat >> /tmp/keys' 2> /dev/null &
sleep 2.5
check "a new window has the keyboard" "$(typed)" abc
point 1210 640; point 1200 650
check "and keeps it while the pointer moves over the desktop" "$(typed)" abc
point 640 400
check "and with the pointer in it" "$(typed)" abc
point 1200 650
check "and when the pointer leaves it" "$(typed)" abc

click
check "a click gives the desktop the keyboard" "$(typed)" ""
click right; type -k Escape
type -k Down -k Down -k Return; sleep 1.5
check "which opens an icon, also after its menu" "$(titles)" "Home/ terminal"
check "and the new window has the keyboard" "$(active)" Home/
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.5
check "only the new window was closed" "$(titles)" terminal
point 640 400; point 1200 650
check "the terminal has the keyboard again" "$(typed)" abc

# Without a click first, so that the menu opens while the terminal has the keyboard.
click right; type -k Up -k Return; sleep 1.5
check "a window from the desktop's menu has the keyboard" "$(hyprctl -j activewindow | jq -r .class)" mgem-control
exit "$failed"
