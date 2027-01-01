#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the menu bar in a real MGEM session, with a mouse and a keyboard. Runs
# inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type". The parts do not depend on each other
# and can run in sessions side by side:
#   bar.sh menus       opening and closing the menus
#   bar.sh applets     what other packages put into the bar
#   bar.sh hidden      leaving parts out of the bar
#   bar.sh zones       the parts at the left, in the centre and at the right, and what hangs from them
#   bar.sh choices     what can be chosen, and logging out
#   bar.sh low         a menu that is longer than the screen is high
#   bar.sh room        the room between parts, a gap, and clicks beside what an applet draws
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Prints the names of the menus that are lit in the bar.
lit() {
    sleep 0.3
    grim -g "0,0 200x28" /tmp/bar.png
    python3 - <<'PY'
import gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf
picture = GdkPixbuf.Pixbuf.new_from_file("/tmp/bar.png")
row, step, data = 14 * picture.get_rowstride(), picture.get_n_channels(), picture.get_pixels()
# In the field beside each name, where no letter is.
print(*[name for name, x in (("Desk", 10), ("File", 51), ("View", 99)) if data[row + x * step] < 60])
PY
}
picture() { grim "/mgem/.project/tools/check/tmp-bar-$1.png" 2> /dev/null; }
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }

menus() {
    check "windows start below the bar" "$(hyprctl -j monitors | jq -c '.[0].reserved')" "[0,28,0,0]"
    point 30 14; click
    check "a click opens a menu" "$(lit)" Desk
    point 90 14; point 140 14
    check "the pointer opens the others" "$(lit)" View
    picture view
    type -k Left
    check "the keyboard too" "$(lit)" File
    type -k Left
    check "also to the stone" "$(lit)" Desk
    type -k Right
    click; click
    check "a click on the name closes it" "$(lit)" ""
    click; point 700 660; click
    check "and so does one elsewhere" "$(lit)" ""
}

end_shell() {
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' < "$process/cmdline" 2> /dev/null | grep -q '^quickshell.*apps/shell.qml'; then kill "${process#/proc/}"; fi
    done
    sleep 0.5
}

# The first and the last row of the bar with something red.
red_rows() {
    grim -g "600,0 680x28" -t ppm - | python3 -I -c '
import sys
data = sys.stdin.buffer.read()[-680 * 28 * 3:]
rows = [i // (680 * 3) for i in range(0, len(data), 3) if data[i] > 200 and data[i + 1] < 40 and data[i + 2] < 40]
print(rows[0], rows[-1]) if rows else print("none")'
}

applets() {
    end_shell
    hyprctl eval "hl.exec_cmd('env MGEM_APPLETS=/mgem/tests/applets mgem-shell > /tmp/shell.log 2>&1')" > /dev/null; sleep 2.5
    picture applets
    local x
    x="$(/mgem/tests/applets/where.sh 600 680)"
    check "an applet is in the bar, and a broken one takes no room" "${x#* }" 30
    point 30 14; click
    check "a menu is open" "$(lit)" Desk
    point "${x% *}" 14; click; sleep 0.5
    check "a click on the applet closes it" "$(lit)" ""
    check "the applet has the look and the window" "$(cat /tmp/probe)" "#fafafa #000000 Cascadia Mono NF 28 true"
    # One that is lower than the bar, beside one that fills it.
    end_shell
    mkdir -p /tmp/uneven/low
    cp -r /mgem/tests/applets/probe /tmp/uneven/
    echo 'import QtQuick; Rectangle { property var theme; property var barWindow; implicitWidth: 10; implicitHeight: 10; color: "red" }' \
        > /tmp/uneven/low/BarWidget.qml
    hyprctl eval "hl.exec_cmd('env MGEM_APPLETS=/tmp/uneven mgem-shell > /tmp/shell.log 2>&1')" > /dev/null; sleep 2.5
    check "a low applet is in the middle of the bar" "$(red_rows)" "9 18"
    # One that ends the shell each time.
    end_shell
    hyprctl eval "hl.exec_cmd('env MGEM_PROBE=ends MGEM_APPLETS=/mgem/tests/applets mgem-shell > /tmp/shell.log 2>&1')" > /dev/null; sleep 7
    x="$(/mgem/tests/applets/where.sh 600 680)"
    point 30 14; click
    check "after three crashes the shell does without applets" "$(lit) ${x#* }" "Desk 0"
    check "what is broken is named in the log" "$(grep -c 'broken/BarWidget.qml' /tmp/shell.log | sed 's/^[1-9][0-9]*$/yes/')" yes
}

# Prints whether there is anything at the right of the bar.
at_right() {
    grim -g "980,0 300x26" -t ppm - | python3 -I -c '
import sys
print("something" if min(sys.stdin.buffer.read()[-300 * 26 * 3:]) < 128 else "nothing")'
}
set_hidden() { echo "{\"barHidden\": \"$1\"}" > ~/.config/mgem/settings.json; sleep 1; }
start_shell() {
    end_shell
    hyprctl eval "hl.exec_cmd('env $1 MGEM_APPLETS=/mgem/tests/applets mgem-shell > /tmp/shell.log 2>&1')" > /dev/null; sleep 2.5
}
# The width of the applet in the bar, 0 without it.
applet() { local x; x="$(/mgem/tests/applets/where.sh 600 680)"; echo "${x#* }"; }

hidden() {
    set_hidden applet:probe
    # This applet ends the shell as soon as it is loaded.
    start_shell MGEM_PROBE=ends
    point 30 14; click
    # The probe leaves a mark when it is loaded: a shell that it had ended would be back without applets.
    sleep 1
    check "an applet that is off is not loaded" "$(lit) $(applet) $(cat /tmp/probe-loaded 2> /dev/null)" "Desk 0 "
    point 700 600; click
    start_shell MGEM_PROBE=stays
    set_hidden ""
    check "switched on, it is in the bar" "$(applet) $(at_right)" "30 something"
    set_hidden applet:probe
    check "switched off, it is gone" "$(applet)" 0
    set_hidden ""
    check "and it comes back" "$(applet)" 30
    set_hidden "workspaces,windows,notices,vpn,layout,volume,battery,clock,awake,applet:probe"
    check "all parts can be left out" "$(applet) $(at_right)" "0 nothing"
    point 30 14; click
    check "the menus stay" "$(lit)" Desk
    picture hidden
}

# Prints the middle of each sign in the bar, from left to right.
signs() {
    point 700 600; sleep 0.8
    grim -g "0,3 1280x20" -t ppm - | python3 -I -c '
import sys
data = sys.stdin.buffer.read()[-1280 * 20 * 3:]
groups = []
for x in range(1280):
    if min(data[(y * 1280 + x) * 3 + 1] for y in range(20)) < 128:
        if groups and x - groups[-1][1] < 10:
            groups[-1][1] = x
        else:
            groups.append([x, x])
print(*((first + last) // 2 for first, last in groups))'
}
# Whether the paper of a menu is at this place.
paper() {
    sleep 0.5
    grim -g "$1,$2 1x1" -t ppm - | tail -c 3 | od -An -tu1 | { read -r r g b; [ "$r$g$b" = 250250250 ] && echo yes || echo no; }
}
# Puts the bell in a zone, with all but it and the workspaces left out.
arranged() {
    echo "{\"barHidden\": \"windows,vpn,layout,volume,battery,clock,awake,background\", \"barParts\": [$1]}" \
        > ~/.config/mgem/settings.json; sleep 1
}

zones() {
    local zone x all
    hyprctl dismissnotify > /dev/null
    for zone in left centre right; do
        arranged "{\"name\": \"notices\", \"zone\": \"$zone\"}, {\"name\": \"workspaces\", \"zone\": \"hidden\"}"
        read -ra all < <(signs)
        x="${all[-1]}"
        case $zone in
            left) check "the bell stands after the menus" "$([ "$x" -gt 120 ] && [ "$x" -lt 300 ] && echo yes)" yes ;;
            centre) check "the bell is in the middle" "$([ "$x" -gt 632 ] && [ "$x" -lt 648 ] && echo yes)" yes ;;
            right) check "the bell is at the right" "$([ "$x" -gt 1240 ] && echo yes)" yes ;;
        esac
        check "nothing hangs there" "$(paper "$((x > 1100 ? 1180 : x + 40))" 50)" no
        point "$x" 14; click
        check "its menu hangs under it at the $zone" "$(paper "$((x > 1100 ? 1180 : x + 40))" 50)" yes
        picture "zones-$zone"
        check "and not far from it" "$(paper "$((x > 700 ? x - 500 : x + 500))" 50)" no
        click
    done
    arranged '{"name": "workspaces", "zone": "left"}, {"name": "notices", "zone": "hidden"}'
    read -ra all < <(signs)
    check "the workspaces stand beside the menus" "$([ "${all[3]}" -lt 250 ] && echo yes)" yes
    point "${all[4]}" 14; click
    check "and are chosen there" "$(hyprctl -j activeworkspace | jq .id)" 2
    printf '{"barParts": "nothing of the kind"}\n' > ~/.config/mgem/settings.json; sleep 1
    read -ra all < <(signs)
    check "a damaged list leaves the bar as usual" "$([ "${all[-1]}" -gt 1200 ] && [ "${all[3]}" -gt 800 ] && echo yes)" yes
    point 30 14; click
    check "and the menus open" "$(lit)" Desk
}

choices() {
    hyprctl eval 'hl.exec_cmd("mgem-files")' > /dev/null; sleep 1.5
    point 140 14; click; point 170 135; click; sleep 0.5
    check "a mode is chosen" "$(mgem mode)" strip
    point 140 14; click; type -k Home -k Down -k Return; sleep 0.5
    check "also with the keyboard" "$(mgem mode)" desktop
    point 140 14; click; point 170 480; click; sleep 1
    check "files are shown as a detailed list" "$(jq -r .fileView ~/.config/mgem/settings.json)" details
    picture details
    point 140 14; click; sleep 0.4; picture view; point 170 621; click; sleep 1
    check "files are sorted by type" "$(jq -r .fileOrder ~/.config/mgem/settings.json)" type
    picture type
    point 140 14; click; point 170 454; click; sleep 1; picture list
    point 140 14; click; point 170 658; click; sleep 0.5
    check "dark mode is switched" "$(jq .dark ~/.config/mgem/settings.json)" true
    grim /tmp/dark.png

    point "$(bar_x 1073)" 14; click; sleep 0.5
    check "a workspace is chosen" "$(hyprctl -j activeworkspace | jq .id)" 2
    point "$(bar_x 1046)" 14; click; sleep 0.5

    point 30 14; click; sleep 0.3; grim /tmp/desk.png; point 60 45; click; sleep 0.8
    check "About is about the program in use" "$(titles)" "About Files Home/"
    type -k Escape; sleep 0.3
    check "and closes" "$(titles)" Home/
    point 30 14; click; point 60 45; click; sleep 0.8
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.5
    point 30 14; click; point 60 45; click; sleep 0.8
    check "closed from outside, it opens again" "$(titles)" "About Files Home/"
    type -k Escape; sleep 0.3
    point 30 14; click; sleep 0.3; type -k Up -k Up -k Up; type -k Return; sleep 0.8
    check "logging out asks first" "$(titles)" "Home/ Log out"
    grim /tmp/logout.png
    type -k Return; sleep 1.5
    check "and then ends the session" "$(hyprctl activeworkspace 2>&1 | grep -c '^workspace ')" 0
}

low() {
    hyprctl eval 'hl.exec_cmd("mgem-files")' > /dev/null; sleep 1.5
    # That makes 800 x 450 of it. In a file, as Hyprland reads all again below.
    mkdir -p ~/.config/mgem
    echo "hl.monitor({ output = '', mode = '1280x720', position = '0x0', scale = 1.6 })" >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 2
    # The mouse moves by pixels, and where it is is known again once it has moved.
    outer pointer move 1 1; sleep 0.3
    point() {
        local x y
        IFS=', ' read -r x y < <(hyprctl cursorpos)
        outer pointer move $((($1 - x) * 8 / 5)) $((($2 - y) * 8 / 5))
    }
    point 131 14; click; sleep 0.5; picture low
    grim -g "120,30 200x410" /tmp/low.png
    type -k End; sleep 0.5; picture low-end
    grim -g "120,30 200x410" /tmp/end.png
    check "the keys bring the lines that were left out" "$(cmp -s /tmp/low.png /tmp/end.png && echo same || echo others)" others
    type -k Escape; sleep 0.3
    point 131 14; click; sleep 0.5; point 170 136; click; sleep 0.8
    check "opened again it begins with the first" "$(mgem mode)" strip
    point 131 14; click; sleep 0.5; type -k End; sleep 0.5
    # The last one is at the lower edge of the screen now.
    point 170 430; click; sleep 1
    check "and the last can be clicked" "$(jq .dark ~/.config/mgem/settings.json)" true
    point 131 14; click; sleep 0.5; point 170 136; sleep 0.3; type -k End; sleep 0.5; type -k Return; sleep 1
    check "the keys lead while the mouse lies still on the menu" "$(jq .dark ~/.config/mgem/settings.json)" false
}

# Prints where what is inked at the right of the bar begins and ends, a part to a line.
inked() {
    point 700 600; sleep 0.8
    grim -g "700,3 580x20" -t ppm - | python3 -I -c '
import sys
data = sys.stdin.buffer.read()[-580 * 20 * 3:]
groups = []
for x in range(580):
    if min(data[(y * 580 + x) * 3] for y in range(20)) < 128:
        if groups and x - groups[-1][1] < 11:
            groups[-1][1] = x + 1
        else:
            groups.append([x, x + 1])
for first, end in groups:
    print(700 + first, 700 + end)'
}
# Whether the number is within 2 of the other.
near() { [ $(($1 - $2)) -ge -2 ] && [ $(($1 - $2)) -le 2 ] && echo yes || echo "$1"; }

room() {
    hyprctl dismissnotify > /dev/null
    mkdir -p /tmp/roomy/roomy
    cat > /tmp/roomy/roomy/BarWidget.qml <<'QML'
import QtQuick
import Quickshell
Item {
    property var theme
    property var barWindow
    implicitWidth: 20
    implicitHeight: theme.barHeight
    Rectangle { anchors.centerIn: parent; width: 16; height: 16; color: "black" }
    MouseArea { anchors.fill: parent; onClicked: Quickshell.execDetached(["sh", "-c", "echo yes >> /tmp/roomy.log"]) }
}
QML
    end_shell
    hyprctl eval "hl.exec_cmd('env MGEM_APPLETS=/tmp/roomy mgem-shell > /tmp/shell.log 2>&1')" > /dev/null; sleep 2.5
    local bell list applet clock parts
    parts='{"name": "notices", "zone": "right"}, {"name": "windows", "zone": "right"}'
    parts+=', {"name": "applet:roomy", "zone": "right"}'
    echo "{\"barHidden\": \"vpn,layout,volume,battery,awake,background,workspaces\", \"barParts\": [$parts]}" \
        > ~/.config/mgem/settings.json; sleep 1
    mapfile -t all < <(inked)
    read -ra bell <<< "${all[0]}"; read -ra list <<< "${all[1]}"
    read -ra applet <<< "${all[2]}"; read -ra clock <<< "${all[3]}"
    picture room
    # The bell's drawing is narrower than its square.
    check "the same room after the bell" "$(near $((list[0] - bell[1])) 18)" yes
    check "after the list of windows and its number" "$(near $((applet[0] - list[1])) 16)" yes
    check "and after an applet" "$(near $((clock[0] - applet[1])) 16)" yes
    check "and at the edge" "$(near $((1280 - ${all[-1]#* })) 16)" yes
    point $((applet[1] + 6)) 14; click; sleep 0.5
    point $((applet[0] - 6)) 14; click; sleep 0.5
    check "an applet is clicked up to its neighbours" "$(grep -c yes /tmp/roomy.log 2> /dev/null)" 2
    parts='{"name": "notices", "zone": "right"}, {"name": "gapa", "zone": "right"}, {"name": "windows", "zone": "right"}'
    parts+=', {"name": "gapb", "zone": "right"}, {"name": "applet:roomy", "zone": "right"}'
    echo "{\"barHidden\": \"vpn,layout,volume,battery,awake,background,workspaces\", \"barParts\": [$parts]}" \
        > ~/.config/mgem/settings.json; sleep 1
    mapfile -t all < <(inked)
    read -ra bell <<< "${all[0]}"; read -ra list <<< "${all[1]}"; read -ra applet <<< "${all[2]}"
    picture room-gap
    check "a gap is as much more room as a sign is wide" "$(near $((list[0] - bell[1])) 37)" yes
    check "also after the list of windows" "$(near $((applet[0] - list[1])) 35)" yes
    parts=${parts/'"windows", "zone": "right"'/'"windows", "zone": "hidden"'}
    echo "{\"barHidden\": \"vpn,layout,volume,battery,awake,background,workspaces\", \"barParts\": [$parts]}" \
        > ~/.config/mgem/settings.json; sleep 1
    mapfile -t all < <(inked)
    read -ra bell <<< "${all[0]}"; read -ra applet <<< "${all[1]}"
    picture room-hidden
    check "without the list its two gaps meet" "$(near $((applet[0] - bell[1])) 56)" yes
}

case "${1:-}" in
    menus | applets | hidden | zones | choices | low | room) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
