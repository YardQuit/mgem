#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the desktop icons in a real MGEM session, with a mouse and a keyboard. Runs
# inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click", "double" and "type". The files are made in the
# container's own home folder.
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This makes and throws away files, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
close() { hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.4; }
# A sum of what an icon's place shows, by its row: 0 is the topmost.
seen() { grim -g "8,$((42 + $1 * 85)) 110x85" - | md5sum; }
# Says "yes" once an icon's place shows something else than before. Where the system
# has no watch left for a folder, MGEM looks every 5 seconds.
changes() {
    for _ in $(seq 25); do
        [ "$(seen "$1")" = "$2" ] || { sleep 0.5; echo yes; return; }
        sleep 0.3
    done
    echo no
}

# The rows are 85 high and begin 14 below the bar.
point 63 75; double; sleep 1.5
check "System opens" "$(titles)" System/
check "and has the keyboard" "$(hyprctl -j activewindow | jq -r .title)" System/
check "the pointer stays" "$(hyprctl cursorpos)" "63, 75"
close
point 63 160; double; sleep 1.5
check "Home opens" "$(titles)" Home/
close

point 63 245; double; sleep 1.5
check "Programs opens" "$(titles)" Programs
close

point 700 400
empty="$(seen 3)"
mkdir -p ~/Desktop/letters
echo hello > ~/Desktop/note.txt
printf '#!/bin/sh\ntouch ~/started\n' > ~/Desktop/tool.sh
chmod +x ~/Desktop/tool.sh
check "a new folder is shown" "$(changes 3 "$empty")" yes
grim /tmp/desktop.png
point 63 330; double; sleep 1.5
check "it opens in a window" "$(titles)" Home/Desktop/letters/
close
point 63 500; double; sleep 1
check "a program is not started" "$(titles) $(ls ~/started 2>/dev/null)" "Not opened "
grim /tmp/refused.png
close

point 700 400; click; sleep 0.3
note="$(seen 4)" bin="$(seen 6)"
gio trash ~/Desktop/note.txt
check "the trash shows that it is full" "$(changes 6 "$bin")" yes
check "the file is gone from the desktop" "$(changes 4 "$note")" yes
point 63 585; double; sleep 1.5
check "Trash opens" "$(titles)" Trash/
# Its first icon: something other than paper.
check "and shows the file" "$([ "$(grim -g "330,205 48x44" -t ppm - | tail -c +16 | tr -d '\377' | wc -c)" -gt 100 ] \
    && echo yes)" yes
grim /tmp/trash.png
close

point 700 400; click right; sleep 0.4; grim /tmp/desktop-menu.png; type -k Escape
click; type -k Down -k Down -k Return; sleep 1.5
check "the keyboard opens the second icon" "$(titles)" Home/
exit "$failed"
