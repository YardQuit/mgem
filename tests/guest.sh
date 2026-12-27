#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that the screen takes the size that the window of a virtual machine offers, in "dev session". The
# machine and its screen are made up.
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes the screen, so it runs only in the container." >&2; exit 2; }
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
size() { hyprctl -j monitors | jq -r '.[0] | "\(.width)x\(.height)"'; }
name="$(hyprctl -j monitors | jq -r '.[0].name')" folder=/tmp/drm
mkdir -p /tmp/bin "$folder/card0-$name" "$folder/card0-Off-1"
echo connected > "$folder/card0-$name/status"; echo disconnected > "$folder/card0-Off-1/status"
offer() { printf '%s\n' "$1" 640x480 > "$folder/card0-$name/modes"; echo change > /tmp/events; sleep 1.5; }
mkfifo /tmp/events; exec 3<> /tmp/events
printf '#!/bin/sh\nexit ${NO_MACHINE:-0}\n' > /tmp/bin/systemd-detect-virt
printf '#!/bin/sh\nexec cat /tmp/events\n' > /tmp/bin/udevadm
chmod +x /tmp/bin/*
export PATH="/tmp/bin:$PATH"
follow() { bash /usr/share/mgem/qml/Mgem/Hyprland/guest.sh "$folder"; }

echo 1000x700 > "$folder/card0-$name/modes"
NO_MACHINE=1 follow
check "outside a virtual machine nothing is done" "$(ls "$XDG_RUNTIME_DIR" | grep -c mgem-guest)" 0
follow > /tmp/guest.log 2>&1 &
sleep 1.5
check "the size at the start" "$(size)" 1000x700
offer 1100x650
check "a new size is taken" "$(size)" 1100x650
hyprctl reload > /dev/null; sleep 1
check "it stays when Hyprland reads its settings again" "$(size)" 1100x650
offer '1x1", x = os.exit() --'
check "what is no size is left alone" "$(size) $(grep -c exit "$XDG_RUNTIME_DIR/mgem-guest.lua")" "1100x650 0"
echo "return { { output = \"$name\", mode = \"1200x600\", position = \"auto\", scale = 1 } }" \
    > ~/.local/state/mgem/hyprland-screens.lua
hyprctl reload > /dev/null; sleep 1; offer 900x640
check "a size chosen in the Control Panel goes first" "$(size)" 1200x600
check "there are no complaints" "$(cat /tmp/guest.log)" ""
exit "$failed"
