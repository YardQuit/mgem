#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that Page Down and Page Up go a page in MGEM's windows. The parts:
#   pagekeys.sh control    the Control Panel, with its search box
#   pagekeys.sh windows    Drives, Shortcuts, Notices and Layouts
#   pagekeys.sh files      a text, pictures, file windows and the programs
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
windows() { hyprctl -j clients | jq length; }
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
# What is seen of the window in use, from so far right of its left edge, without the pointer and without a caret
# that a box at its top may have.
seen() {
    local left="${1:-0}" top="${2:-0}" x y w h
    read -r x y w h < <(hyprctl -j activewindow | jq -r '"\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"')
    grim -g "$((x + left)),$((y + top)) $((w - left))x$((h - top))" -t ppm - | sha256sum
}
differs() { [ "$2" != "$3" ] && echo "PASS $1" || { echo "FAIL $1: nothing moved"; failed=1; }; }
down() { type -k Next; }
up() { type -k Prior; }
finish() { hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.8; }

case "${1:-}" in
control)
    mgem-control > /tmp/control.log 2>&1 & sleep 3
    # Right of the sections and the search box.
    pane() { seen 240; }
    start=$(pane)
    down; one=$(pane); differs "Page Down scrolls the Control Panel" "$start" "$one"
    up; check "and Page Up scrolls back" "$(pane)" "$start"
    wtype -s 300 -P Next -s 2500 -p Next -s 300; sleep 0.5; held=$(pane)
    for _ in $(seq 10); do down; done
    check "held down it goes on to the end" "$held" "$(pane)"
    differs "which is more than a page away" "$one" "$held"
    for _ in $(seq 10); do up; done
    check "and up to the top again" "$(pane)" "$start"
    type -k Tab; down; differs "it scrolls where no text box has the keyboard" "$start" "$(pane)"
    up
    type -M ctrl f -m ctrl; type zzzz; down
    type -k Escape; sleep 0.3
    check "Escape ends a search that a page was asked in" "$(windows)" 1
    type -k Escape; sleep 0.8
    check "the panel closes" "$(windows)" 0 ;;
windows)
    mkdir -p /tmp/made
    python3 -I -c 'import json
drive = lambda n: {"name": f"Drive {n}", "size": 10**9, "volumes": [{"device": f"/dev/sd{n}", "size": 10**9}]}
print(json.dumps({"format": 0, "drives": [drive(n) for n in range(30)]}))' > /tmp/made/drives.json
    printf '#!/usr/bin/sh\ncat /tmp/made/drives.json\n' > /tmp/made/homeport; chmod +x /tmp/made/homeport
    PATH=/tmp/made:$PATH mgem-drives > /tmp/drives.log 2>&1 & sleep 3
    start=$(seen)
    down; one=$(seen); differs "Page Down scrolls Drives, where nothing has the keyboard" "$start" "$one"
    up; check "Page Up scrolls back" "$(seen)" "$start"
    finish

    mgem-shortcuts > /tmp/shortcuts.log 2>&1 & sleep 3
    down; one=$(seen); down; two=$(seen)
    differs "Page Down goes on in the list of Shortcuts" "$one" "$two"
    # The list does not scroll back for one page up, which is in view already.
    up; differs "Page Up goes back in it" "$two" "$(seen)"
    down; check "and as far as Page Down went" "$(seen)" "$two"
    finish

    mkdir -p ~/.local/state/mgem
    jq -n '{ notices: [range(1; 40) | { id: ., rev: 0, time: 1000000000000, app: "", name: "Mail", title: "Letter \(.)",
        text: "", critical: false, unread: true, wait: 7, icon: "", picture: "", themed: false, actions: [] }] }' \
        > ~/.local/state/mgem/notices.json
    mgem-notices > /tmp/notices.log 2>&1 & sleep 3
    # Below the search box.
    down; one=$(seen 0 90); down; two=$(seen 0 90)
    differs "Page Down goes on among the notices" "$one" "$two"
    up; differs "and Page Up back" "$two" "$(seen 0 90)"
    finish

    jq -n '{ stripLayouts: [range(1; 25) | { name: "Layout \(.)", widths: [50, 50] }] }' > ~/.config/mgem/settings.json
    sleep 1
    mgem-layout > /tmp/layout.log 2>&1 & sleep 3
    # Once there and back, after which the window is drawn the same each time.
    down; up
    start=$(seen)
    down; one=$(seen); differs "Page Down chooses a layout further down" "$start" "$one"
    up; check "and Page Up the one before" "$(seen)" "$start"
    finish
    check "there are no complaints" "$(cat /tmp/{drives,shortcuts,notices,layout}.log | grep -E 'WARN|ERROR' \
        | grep -vE 'locale|textinput|openwindow for workspace')" "" ;;
files)
    mkdir -p ~/made/many ~/made/pictures
    seq 300 > ~/made/long.txt
    mgem-text ~/made/long.txt > /tmp/text.log 2>&1 & sleep 3
    line() { grep -n "$1" ~/made/long.txt | cut -d: -f1; }
    save() { type -M ctrl s -m ctrl; sleep 0.8; }
    down; down; type X; save
    at=$(line X); check "Page Down takes the cursor of a text further" "$([ "${at:-0}" -gt 20 ] && echo yes)" yes
    up; type Y; save
    back=$(line Y); check "and Page Up back again" "$([ "${back:-999}" -lt "${at:-0}" ] && echo yes)" yes
    finish

    for name in a b c; do grim -g "0,0 200x100" ~/made/pictures/$name.png; done
    mgem-pictures ~/made/pictures/a.png > /tmp/pictures.log 2>&1 & sleep 3
    title() { hyprctl -j activewindow | jq -r .title; }
    first=$(title)
    down; second=$(title); differs "Page Down shows the next picture" "$first" "$second"
    up; check "Page Up the one before" "$(title)" "$first"
    finish

    for name in $(seq 100 250); do : > ~/made/many/$name; done
    mgem-files ~/made/many > /tmp/files.log 2>&1 & sleep 3
    # Below the title and the line under it. After once there and back, which changes how the window is drawn.
    down; up
    start=$(seen 0 60)
    down; one=$(seen 0 60); differs "Page Down goes down in a file window" "$start" "$one"
    up; check "and Page Up back" "$(seen 0 60)" "$start"
    finish

    mgem-programs > /tmp/programs.log 2>&1 & sleep 3
    start=$(seen)
    down; differs "Page Down goes down among the programs" "$start" "$(seen)"
    finish
    check "there are no complaints" "$(cat /tmp/{text,pictures,files,programs}.log | grep -E 'WARN|ERROR' \
        | grep -vE 'locale|textinput|openwindow for workspace')" "" ;;
*) echo "FAIL there is no part \"${1:-}\""; exit 2 ;;
esac
exit "$failed"
