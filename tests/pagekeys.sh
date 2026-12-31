#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that Super+V and Super+Shift+V go a page in MGEM's windows, by sending them Page Down
# and Page Up. The parts:
#   pagekeys.sh control    the Control Panel, with its search box
#   pagekeys.sh windows    Drives, Shortcuts, Notices and Layouts
#   pagekeys.sh files      a text, pictures, a PDF, file windows and the programs
#   pagekeys.sh open       the box of the launcher and an open menu, over a terminal
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
windows() { hyprctl -j clients | jq length; }
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
# What is seen of the window in use, from so far right of its left edge, without the pointer and without a caret
# that a box at its top may have.
seen() {
    local left="${1:-0}" top="${2:-0}" x y w h
    read -r x y w h < <(hyprctl -j activewindow | jq -r '"\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"')
    grim -g "$((x + left)),$((y + top)) $((w - left))x$((h - top))" -t ppm - | sha256sum
}
screen() { grim -t ppm - | sha256sum; }
differs() { [ "$2" != "$3" ] && echo "PASS $1" || { echo "FAIL $1: nothing moved"; failed=1; }; }
# Waits for what is seen to be $2 again, as long as a caret that blinks in a box can keep it from being.
comes_back() {
    local now
    for _ in $(seq 30); do
        now=$(seen)
        [ "$now" = "$2" ] && break
        sleep 0.1
    done
    check "$1" "$now" "$2"
}
# Super is held as by a hand. The keyboard of "type" has Page Down and Page Up only when it is told of them,
# also to be sent on.
with_super() { wtype -s 200 -p Next -p Prior -P Super_L -M logo -s 60 "$@" -s 60 -m logo -p Super_L -s 300; }
down() { with_super -k v; }
up() { with_super -P Shift_L -M shift -k v -m shift -p Shift_L; }
held_down() { with_super -P v -s 2500 -p v; sleep 0.5; }
finish() { hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.8; }
# No complaints in these logs.
quiet() {
    check "there are no complaints" "$(cat "$@" | grep -E 'WARN|ERROR' \
        | grep -vE 'locale|textinput|openwindow for workspace')" ""
}

case "${1:-}" in
control)
    mgem-control > /tmp/control.log 2>&1 & sleep 3
    # Right of the sections and the search box.
    pane() { seen 240; }
    start=$(pane)
    down; one=$(pane); differs "Super+V scrolls the Control Panel right after it opens" "$start" "$one"
    up; check "and Super+Shift+V scrolls back" "$(pane)" "$start"
    held_down; held=$(pane)
    for _ in $(seq 10); do down; done
    check "held down it goes on to the end" "$held" "$(pane)"
    differs "which is more than a page away" "$one" "$held"
    for _ in $(seq 10); do up; done
    check "and up to the top again" "$(pane)" "$start"
    type -k Tab; down; differs "it scrolls where no text box has the keyboard" "$start" "$(pane)"
    up
    type -M ctrl f -m ctrl; sleep 0.5; empty=$(pane)
    down; differs "it scrolls with the keyboard in the empty search box" "$empty" "$(pane)"
    up; check "and back" "$(pane)" "$empty"
    # Once there and back, after which what was found is drawn the same each time.
    type e; sleep 0.8; down; up; found=$(seen)
    down; differs "it scrolls what a search found" "$found" "$(seen)"
    up; comes_back "and leaves the text in the box as it was" "$found"
    type -k Escape; sleep 0.3
    check "Escape ends the search" "$(windows)" 1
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
    down; one=$(seen); differs "Super+V scrolls Drives, where nothing has the keyboard" "$start" "$one"
    up; check "Super+Shift+V scrolls back" "$(seen)" "$start"
    finish

    mgem-shortcuts > /tmp/shortcuts.log 2>&1 & sleep 3
    down; one=$(seen); down; two=$(seen)
    differs "Super+V goes on in the list of Shortcuts" "$one" "$two"
    # The list does not scroll back for one page up, which is in view already.
    up; differs "Super+Shift+V goes back in it" "$two" "$(seen)"
    down; check "and as far as Super+V went" "$(seen)" "$two"
    finish

    mkdir -p ~/.local/state/mgem
    jq -n '{ notices: [range(1; 40) | { id: ., rev: 0, time: 1000000000000, app: "", name: "Mail", title: "Letter \(.)",
        text: "", critical: false, unread: true, wait: 7, icon: "", picture: "", themed: false, actions: [] }] }' \
        > ~/.local/state/mgem/notices.json
    mgem-notices > /tmp/notices.log 2>&1 & sleep 3
    # Below the search box.
    down; one=$(seen 0 90); down; two=$(seen 0 90)
    differs "Super+V goes on among the notices" "$one" "$two"
    up; differs "and Super+Shift+V back" "$two" "$(seen 0 90)"
    finish

    jq -n '{ stripLayouts: [range(1; 25) | { name: "Layout \(.)", widths: [50, 50] }] }' > ~/.config/mgem/settings.json
    sleep 1
    mgem-layout > /tmp/layout.log 2>&1 & sleep 3
    # Once there and back, after which the window is drawn the same each time.
    down; up
    start=$(seen)
    down; differs "Super+V chooses a layout further down" "$start" "$(seen)"
    up; check "and Super+Shift+V the one before" "$(seen)" "$start"
    finish
    quiet /tmp/{drives,shortcuts,notices,layout}.log ;;
files)
    mkdir -p ~/made/many ~/made/pictures
    seq 300 > ~/made/long.txt
    mgem-text ~/made/long.txt > /tmp/text.log 2>&1 & sleep 3
    line() { grep -n "$1" ~/made/long.txt | cut -d: -f1; }
    save() { type -M ctrl s -m ctrl; sleep 0.8; }
    down; down; type X; save
    at=$(line X); check "Super+V takes the cursor of a text further" "$([ "${at:-0}" -gt 20 ] && echo yes)" yes
    up; type Y; save
    back=$(line Y); check "and Super+Shift+V back again" "$([ "${back:-999}" -lt "${at:-0}" ] && echo yes)" yes
    check "and neither types a v" "$(grep -ci v ~/made/long.txt)" 0
    finish

    for name in a b c; do grim -g "0,0 200x100" ~/made/pictures/$name.png; done
    mgem-pictures ~/made/pictures/a.png > /tmp/pictures.log 2>&1 & sleep 3
    title() { hyprctl -j activewindow | jq -r .title; }
    first=$(title)
    down; differs "Super+V shows the next picture" "$first" "$(title)"
    up; check "Super+Shift+V the one before" "$(title)" "$first"
    finish

    # A PDF of five pages, made of pictures.
    python3 -I -c 'pages = 5
kids = " ".join(f"{3 + 2 * n} 0 R" for n in range(pages))
parts = ["<< /Type /Catalog /Pages 2 0 R >>", f"<< /Type /Pages /Kids [{kids}] /Count {pages} >>"]
for n in range(pages):
    text = f"BT /F 80 Tf 60 {600 - n * 80} Td (Page {n + 1}) Tj ET"
    parts.append(f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents {4 + 2 * n} 0 R "
                 f"/Resources << /Font << /F {3 + 2 * pages} 0 R >> >> >>")
    parts.append(f"<< /Length {len(text)} >>\nstream\n{text}\nendstream")
parts.append("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
out, at = "%PDF-1.4\n", []
for n, part in enumerate(parts):
    at.append(len(out)); out += f"{n + 1} 0 obj\n{part}\nendobj\n"
table = len(out)
out += f"xref\n0 {len(parts) + 1}\n0000000000 65535 f \n" + "".join(f"{a:010} 00000 n \n" for a in at)
out += f"trailer\n<< /Size {len(parts) + 1} /Root 1 0 R >>\nstartxref\n{table}\n%%EOF\n"
open("/tmp/five.pdf", "w").write(out)'
    mgem-pdf /tmp/five.pdf > /tmp/pdf.log 2>&1 & sleep 3
    start=$(seen)
    down; differs "Super+V goes on in a PDF" "$start" "$(seen)"
    up; check "and Super+Shift+V back" "$(seen)" "$start"
    finish

    for name in $(seq 100 250); do : > ~/made/many/$name; done
    mgem-files ~/made/many > /tmp/files.log 2>&1 & sleep 3
    # Below the title and the line under it. After once there and back, which changes how the window is drawn.
    down; up
    start=$(seen 0 60)
    down; differs "Super+V goes down in a file window" "$start" "$(seen 0 60)"
    up; check "and Super+Shift+V back" "$(seen 0 60)" "$start"
    finish

    mgem-programs > /tmp/programs.log 2>&1 & sleep 3
    start=$(seen)
    down; differs "Super+V goes down among the programs" "$start" "$(seen)"
    finish
    quiet /tmp/{text,pictures,pdf,files,programs}.log ;;
open)
    : > /tmp/tty
    kitty sh -c 'stty raw -echo; exec cat >> /tmp/tty' > /tmp/kitty.log 2>&1 & sleep 3
    heard() { cat -v /tmp/tty; : > /tmp/tty; }
    mgem launch; sleep 1.5; type a; sleep 0.8
    # The clock of the bar is left out.
    below() { grim -g "0,40 1280x680" -t ppm - | sha256sum; }
    down; up; start=$(below)
    down; differs "Super+V goes down in the box of the launcher" "$start" "$(below)"
    up; check "and Super+Shift+V back, typing nothing" "$(below)" "$start"
    check "and the terminal behind it gets nothing" "$(heard)" ""
    type -k Escape; sleep 0.8
    point 30 14; click; sleep 0.8; start=$(below)
    down; up
    check "an open menu stays as it is" "$(below)" "$start"
    check "and the terminal gets nothing then either" "$(heard)" ""
    type -k Escape; sleep 0.8; down
    check "which it does once the menu is closed" "$(heard)" "^[[6~" ;;
*) echo "FAIL there is no part \"${1:-}\""; exit 2 ;;
esac
exit "$failed"
