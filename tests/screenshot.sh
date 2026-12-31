#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks pictures of the screen in a real MGEM session. Runs inside a session on a screen of 1280 x 720 at scale 1, started
# by "dev session", which gives it "point", "click", "drag" and "type". The parts do not depend on each other:
#   screenshot.sh keys      the three keys, the very pixels, the file, the clipboard and the notice
#   screenshot.sh choose    a part by mouse and keyboard, and leaving
#   screenshot.sh still     the screen stands still, two presses at once, and a program that is killed
#   screenshot.sh secret    a locked screen, a question for a password, and windows that are not to be seen
#   screenshot.sh wait      the seconds before it, and the lock or a question that comes in them
#   screenshot.sh folders   a folder that is missing, a link or closed, a full disk and no clipboard
#   screenshot.sh screens   a second screen with another scale, and one that goes while a part is chosen
#   screenshot.sh start     the small window that asks what is wanted
#   screenshot.sh edit      cutting, drawing, writing and covering up, undone and saved
#   screenshot.sh notice    a click on the notice opens the picture
#   screenshot.sh other     a picture that is not one of the screen, one that cannot be saved, and closing
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
# Prints the numbers of the processes of Quickshell with this file.
processes() {
    local process
    for process in /proc/[0-9]*; do
        { tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null | grep -q "^quickshell .*$1" && echo "${process#/proc/}"
    done
}
# The notices are on the bus of the session, which this script is not started from.
export "$(tr '\0' '\n' < "/proc/$(processes apps/shell.qml)/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=')"
folder=~/Pictures/Screenshots
settings=~/.config/mgem/settings.json
count() { find "$folder" -maxdepth 1 -name '*.png' 2> /dev/null | wc -l; }
newest() { find "$folder" -maxdepth 1 -name '*.png' -printf '%T@ %p\n' | sort -n | tail -1 | cut -d' ' -f2-; }
wait_for() { # wait_for WANTED COMMAND...
    local wanted="$1"; shift
    for _ in $(seq 50); do [ "$("$@")" = "$wanted" ] && return; sleep 0.1; done
}
# Whether a layer with this name is there, by Hyprland.
layer() { hyprctl -j layers | grep -c "\"namespace\": \"$1\""; }
capture() { processes apps/capture.qml | wc -l; }
choosing() { wait_for 1 layer mgem-capture; sleep 0.4; }
# Compares a picture with a part of another, "left,top,width,height", and says how large it is and how many pixels differ.
compare() {
    python3 -I - "$@" <<'P'
import cairo, sys
one, other = (cairo.ImageSurface.create_from_png(path) for path in sys.argv[1:3])
left, top, width, height = map(int, sys.argv[3].split(","))
mine, step, theirs, stride = bytes(one.get_data()), one.get_stride(), bytes(other.get_data()), other.get_stride()
wide, high = one.get_width(), one.get_height()
if (wide, high) != (width, height):
    sys.exit(print(f"{wide}x{high}"))
def points(data, start):
    return [data[at:at + 3] for at in range(start, start + width * 4, 4)]
differ = sum(one != other for y in range(height)
    for one, other in zip(points(mine, y * step), points(theirs, (y + top) * stride + left * 4)))
print(f"{wide}x{high}, {differ} differ")
P
}
# The colour of a place in a picture.
colour() {
    python3 -I - "$@" <<'P'
import cairo, sys
picture = cairo.ImageSurface.create_from_png(sys.argv[1])
at = int(sys.argv[3]) * picture.get_stride() + int(sys.argv[2]) * 4
blue, green, red = picture.get_data()[at:at + 3]
print(f"{red:02x}{green:02x}{blue:02x}")
P
}
window() { # window TITLE COLOUR X Y WIDTH HEIGHT
    kitty --title "$1" -o background="$2" -o cursor="$2" -o hide_window_decorations=yes sleep 1000 2> /dev/null &
    for _ in $(seq 100); do hyprctl -j activewindow | grep -q "\"title\": \"$1\"" && break; sleep 0.1; done
    sleep 0.3
    hyprctl eval "local w = 'title:^$1\$'; hl.dispatch(hl.dsp.window.resize({ window = w, x = $5, y = $6 }))
        hl.dispatch(hl.dsp.window.move({ window = w, x = $3, y = $4 }))" > /dev/null
    sleep 0.5
}
place() { hyprctl -j clients | jq -r --arg title "$1" '.[] | select(.title == $title) | (.at + .size) | join(",")'; }
# A question for a password is only a layer to all but mgem-shell.
question() {
    cat > /tmp/question.qml <<'Q'
import QtQuick
import Quickshell
import Quickshell.Wayland
ShellRoot {
    PanelWindow {
        implicitWidth: 300; implicitHeight: 200; color: "#ff00ff"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "mgem-password"
    }
}
Q
    quickshell --path /tmp/question.qml > /dev/null 2>&1 & question=$!
    wait_for 1 layer mgem-password; sleep 0.3
}
# Makes a picture of 400 x 300 in one colour, in which "secret" is written.
picture() {
    mkdir -p "$(dirname "$1")"
    python3 -I - "$1" <<'P'
import cairo, sys
surface = cairo.ImageSurface(cairo.FORMAT_RGB24, 400, 300)
context = cairo.Context(surface)
context.set_source_rgb(0x30 / 255, 0xa0 / 255, 0xc0 / 255)
context.paint()
context.set_source_rgb(1, 1, 0)
context.rectangle(200, 100, 60, 20)
context.fill()
surface.write_to_png(sys.argv[1])
P
}
# Opens the window with a picture, and finds where that begins on the screen: "left" and "top".
edit() {
    mgem-screenshot "$1" 2> /tmp/editor.log & editor=$!
    left=
    for _ in $(seq 60); do
        grim /tmp/window.png
        read -r left top < <(python3 -I -c '
import cairo
picture = cairo.ImageSurface.create_from_png("/tmp/window.png")
at = bytes(picture.get_data()).find(b"\xc0\xa0\x30\xff" * 9)
if at >= 0:
    print(at % picture.get_stride() // 4, at // picture.get_stride())')
        [ -n "${left:-}" ] && break
        sleep 0.2
    done
    sleep 0.5
}
draw() { drag $((left + $1)) $((top + $2)) $((left + $3)) $((top + $4)); sleep 0.3; }
opened() { hyprctl -j clients | grep -c '"class": "mgem-screenshot"'; }
# What Quickshell has to say about the program that is in a file.
complaints() { grep -E 'WARN|ERROR' "$1" | grep -v locale; }
gone() { # nothing of a picture is left
    check "nothing of it is left${1:+ $1}" "$(capture) $(layer mgem-capture) $(ls "$XDG_RUNTIME_DIR" | grep -c '^mgem-capture$')" "0 0 0"
}

case "${1:-}" in
keys)
    window one "#204060" 200 150 500 300
    point 1270 710; sleep 0.5
    grim /tmp/all.png
    type -M logo -k Print -m logo; wait_for 1 count; sleep 0.7
    check "Super+Print has the very pixels of the screen" "$(compare "$(newest)" /tmp/all.png 0,0,1280,720)" "1280x720, 0 differ"
    check "only the person can read it" "$(stat -c %a "$(newest)") $(stat -c %a "$folder")" "600 700"
    check "it has a name with the time" "$(basename "$(newest)" | sed 's/[0-9]/0/g')" "screenshot_0000-00-00_00-00-00.png"
    check "the clipboard has it" "$(wl-paste --type image/png | cmp - "$(newest)" && echo same)" same
    check "there is a notice" "$(layer mgem-notices)" 1
    gone
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "title:^one$" }))' > /dev/null
    # The notice has to be gone.
    sleep 8; grim /tmp/all.png
    IFS=, read -r x y w h < <(place one)
    around="$(hyprctl repl 'return mgem.pictures.seen()' | jq -r '.windows[] | select(.used) | .around | map(round) | join(" ")')"
    read -r left above right below <<< "$around"
    type -M shift -k Print -m shift; wait_for 2 count; sleep 0.5
    check "Shift+Print has the window with its frame" "$(compare "$(newest)" /tmp/all.png \
        $((x - left)),$((y - above)),$((w + left + right)),$((h + above + below)))" "$((w + left + right))x$((h + above + below)), 0 differ"
    echo '{"screenshotFrame": false}' > "$settings"; sleep 1.5
    mgem-screenshot window & wait_for 3 count; sleep 0.5
    check "or without" "$(compare "$(newest)" /tmp/all.png "$x,$y,$w,$h")" "${w}x$h, 0 differ"
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ workspace = 5 }))' > /dev/null; sleep 0.5
    mgem-screenshot window & sleep 2.5
    check "without a window there is no picture" "$(count)" 3
    gone ;;
choose)
    window one "#204060" 200 150 500 300
    point 1270 710; sleep 0.3; grim /tmp/all.png
    type -k Print; choosing
    check "Print lets one choose, on one screen" "$(layer mgem-capture)" 1
    grim /tmp/veil.png
    check "the rest is darker" "$([ "$(colour /tmp/veil.png 1000 600)" != "$(colour /tmp/all.png 1000 600)" ] && echo darker)" darker
    drag 100 100 400 350; wait_for 1 count; sleep 0.5
    check "a part that is drawn" "$(compare "$(newest)" /tmp/all.png 100,100,300,250)" "300x250, 0 differ"
    gone
    sleep 8
    mgem-screenshot part 2> /tmp/part.log & choosing
    point 400 300; grim /tmp/veil.png
    check "the window under the pointer is bright" "$(colour /tmp/veil.png 600 400) $(colour /tmp/veil.png 220 130)" "204060 $(colour /tmp/all.png 220 130)"
    click; wait_for 2 count; sleep 0.5
    IFS=, read -r x y w h < <(place one)
    check "a click takes the window there" "$(compare "$(newest)" /tmp/all.png "$((x - 1)),$((y - 29)),$((w + 2)),$((h + 47))")" "$((w + 2))x$((h + 47)), 0 differ"
    sleep 8
    type -k Print; choosing
    type -k Right -k Right -M shift -k Left -m shift -k Return; wait_for 3 count; sleep 0.5
    check "without complaints" "$(complaints /tmp/part.log)" ""
    check "the keyboard does too" "$(compare "$(newest)" /tmp/all.png 330,180,630,360)" "630x360, 0 differ"
    sleep 8
    type -k Print; choosing
    type -k Escape; sleep 0.5
    check "Escape leaves" "$(count)" 3
    gone
    type "typed after" ; sleep 0.3
    check "and the keyboard is back" "$(hyprctl -j activewindow | jq -r .title)" one ;;
still)
    window one "#204060" 200 150 500 300
    type -k Print; choosing
    hyprctl eval 'hl.dispatch(hl.dsp.window.move({ window = "title:^one$", x = 700, y = 400 }))' > /dev/null; sleep 0.5
    grim /tmp/veil.png
    drag 300 200 400 300; wait_for 1 count; sleep 0.5
    check "what has moved since is where it was" "$(colour "$(newest)" 50 50)" 204060
    mgem-screenshot part & mgem-screenshot part & mgem-screenshot screen & choosing; sleep 1
    check "of three at once one is there" "$(capture) $(layer mgem-capture)" "1 1"
    kill -KILL "$(processes apps/capture.qml)"; sleep 0.7
    grim /tmp/thawed.png
    check "when its program is killed the screen goes on" "$(layer mgem-capture) $(colour /tmp/thawed.png 750 450)" "0 204060"
    check "and that is told" "$(layer mgem-notices) $(count)" "1 1"
    gone "either"
    # As a power cut in the middle would leave it.
    mkdir "$XDG_RUNTIME_DIR/mgem-capture"; echo old > "$XDG_RUNTIME_DIR/mgem-capture/part"
    mgem-screenshot part & choosing; type -k Escape; sleep 0.7
    check "what an earlier one left does not count" "$(count)" 1
    gone "of that"
    mgem-screenshot part & ending=$!; choosing; kill "$ending"; wait_for 0 capture; sleep 0.3
    check "told to end, it does so at once" "$(layer mgem-capture) $(count)" "0 1"
    gone "after it"
    mgem-screenshot & ending=$!; wait_for 1 opened; kill "$ending"; wait_for 0 opened
    check "as does its window" "$(opened)" 0 ;;
secret)
    window one "#204060" 200 150 500 300
    question
    mgem-screenshot screen; mgem-screenshot part; mgem-screenshot window
    check "none while a password is asked for" "$(count)" 0
    grim /tmp/all.png
    check "nor does another program see it" "$(python3 -I -c 'import cairo
picture = cairo.ImageSurface.create_from_png("/tmp/all.png")
print(bytes(picture.get_data()).count(b"\xff\x00\xff"))')" 0
    kill "$question"; wait_for 0 layer mgem-password
    mgem-screenshot part & choosing
    question; sleep 0.7
    check "a question that comes ends the choice" "$(count)" 0
    gone "then"
    kill "$question"; wait_for 0 layer mgem-password
    mgem-screenshot part & choosing
    mgem-lock wait; sleep 1
    check "so does the lock" "$(hyprctl -j locked | jq .locked) $(count)" "true 0"
    gone "under the lock"
    mgem-screenshot screen; mgem-screenshot part; mgem-screenshot window
    check "none of a locked screen" "$(count)" 0
    type "open sesame" -k Return; sleep 1.5
    check "it opens" "$(hyprctl -j locked | jq .locked)" false
    hyprctl eval 'hl.window_rule({ match = { title = "^one$" }, no_screen_share = true })' > /dev/null; sleep 0.7
    mgem-screenshot screen & wait_for 1 count; sleep 0.5
    IFS=, read -r x y w h < <(place one)
    check "a window that asks not to be seen is black" "$(colour "$(newest)" $((x + 50)) $((y + 50)))" 000000 ;;
wait)
    window one "#204060" 200 150 500 300
    mgem-screenshot screen --delay 2 & sleep 1
    check "the seconds are shown" "$(layer mgem-countdown) $(count)" "1 0"
    wait_for 1 count; sleep 0.3
    grim /tmp/all.png
    check "and are not in the picture" "$(python3 -I -c '
import cairo, sys
one, other = (cairo.ImageSurface.create_from_png(path) for path in sys.argv[1:])
at = 650 * one.get_stride() + 1160 * 4
print(bytes(one.get_data()[at:at + 400]) == bytes(other.get_data()[at:at + 400]))' "$(newest)" /tmp/all.png)" True
    mgem-screenshot screen --delay 3 & sleep 1.5
    question; sleep 3
    check "a question for a password ends the wait" "$(count) $(layer mgem-countdown)" "1 0"
    kill "$question"; wait_for 0 layer mgem-password
    mgem-screenshot screen --delay 3 & sleep 1
    mgem-lock wait; sleep 3.5
    check "so does the lock" "$(count)" 1
    type "open sesame" -k Return; sleep 1.5
    gone
    mgem-screenshot part --delay x 2> /dev/null
    check "a delay is a number" "$?" 2 ;;
folders)
    window one "#204060" 200 150 500 300
    # What the notice said last.
    said() { tail -1 ~/.local/state/mgem/notices.json 2> /dev/null | jq -r '.notices[0].title // empty'; }
    mkdir -p ~/elsewhere ~/Pictures; ln -s ~/elsewhere "$folder"
    mgem-screenshot screen > /tmp/path 2> /dev/null & sleep 2.5
    check "a link to a folder is followed" "$(find ~/elsewhere -name '*.png' | wc -l)" 1
    rm "$folder"; ln -s ~/nowhere "$folder"
    mgem-screenshot screen > /tmp/path 2> /tmp/said; sleep 0.5
    check "one that leads nowhere is not filled in" "$([ -e ~/nowhere ] && echo made)$(grep -c 'is no folder' /tmp/said)" 1
    check "but it can be pasted" "$(wl-paste --list-types | grep -c image/png)" 1
    rm "$folder"; mkdir -m 500 "$folder"
    mgem-screenshot screen > /tmp/path 2> /tmp/said
    check "a closed folder is told" "$(grep -c 'cannot be written to' /tmp/said)" 1
    rmdir "$folder"; mkdir "$folder"
    (ulimit -f 2; mgem-screenshot screen > /dev/null 2> /tmp/said)
    check "a file that finds no room leaves nothing" "$(ls -A "$folder" | wc -l)" 0
    gone
    mkdir /tmp/none; printf '#!/bin/sh\nexit 1\n' > /tmp/none/wl-copy; chmod +x /tmp/none/wl-copy
    PATH="/tmp/none:$PATH" mgem-screenshot screen > /dev/null 2> /tmp/said & wait_for 1 count; sleep 1
    check "without a clipboard it is saved" "$(count) $(grep -c 'not copied' /tmp/said)" "1 1"
    gone ;;
screens)
    window one "#204060" 200 150 500 300
    hyprctl output create headless SECOND > /dev/null
    hyprctl eval 'hl.monitor({ output = "SECOND", mode = "1600x900@60", position = "1280x0", scale = 1.25 })' > /dev/null; sleep 1.5
    # The mouse is that of a window as large as the first screen, and cannot leave it.
    there() { hyprctl eval 'hl.dispatch(hl.dsp.focus({ monitor = "SECOND" }))' > /dev/null; sleep 0.5; }
    there; grim -o SECOND /tmp/second.png
    type -M logo -k Print -m logo; wait_for 1 count; sleep 0.5
    check "the screen in use, at its own scale" "$(compare "$(newest)" /tmp/second.png 0,0,1600,900)" "1600x900, 0 differ"
    sleep 8; there
    type -k Print; wait_for 2 layer mgem-capture; sleep 0.5
    type -k Right -M shift -k Left -m shift -k Return; wait_for 2 count; sleep 0.5
    check "a part of it has its pixels" "$(compare "$(newest)" /tmp/second.png 400,225,790,450)" "790x450, 0 differ"
    sleep 8; there
    type -k Print; wait_for 2 layer mgem-capture; sleep 0.5
    hyprctl output remove SECOND > /dev/null; sleep 1
    check "the other stays when one goes" "$(layer mgem-capture)" 1
    type -k Return; wait_for 3 count; sleep 0.5
    check "and has the keyboard" "$(file -b "$(newest)" | grep -o '1280 x 720')" "1280 x 720"
    gone ;;
start)
    window one "#204060" 200 150 500 300
    mgem-screenshot & wait_for 1 opened; sleep 1
    grim /tmp/start.png
    type -k Escape; wait_for 0 opened
    check "Escape closes it" "$(opened) $(count) $(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'mgem-screenshot*' | wc -l)" "0 0 0"
    echo '{"screenshotDelay": 2}' > "$settings"; sleep 1
    mgem-screenshot & wait_for 1 opened; sleep 1
    type -k Tab -k Tab -k Return; sleep 1.3
    check "its delay is kept" "$(layer mgem-countdown)" 1
    wait_for 1 count; sleep 0.5
    grim /tmp/all.png
    check "and it is not in the picture itself" "$(colour "$(newest)" 640 330) $(opened)" "$(colour /tmp/all.png 640 330) 0"
    gone ;;
edit)
    file="$folder/one.png"; picture "$file"; chmod 644 "$file"
    edit "$file"
    check "the picture is shown at its own size" "$(colour /tmp/window.png $((left + 399)) $((top + 299)))" 30a0c0
    # The yellow box is what nobody is to see.
    type u; draw 190 90 270 130
    type a; draw 20 200 120 200
    type p; draw 20 250 120 250
    type t; point $((left + 200)) $((top + 200)); click; type "cap u"; type -k Return
    type -M ctrl s -m ctrl; sleep 1.5
    check "what is covered is solid" "$(for at in "190 90" "269 129" "230 110"; do colour "$file" $at; done | paste -sd' ')" "000000 000000 000000"
    check "to its edge" "$(for at in "189 110" "270 110" "230 89" "230 130"; do colour "$file" $at; done | paste -sd' ')" "30a0c0 30a0c0 30a0c0 30a0c0"
    check "the arrow and the line are there" "$(colour "$file" 60 200) $(colour "$file" 60 250)" "d02020 d02020"
    check "and the text" "$(python3 -I -c 'import cairo, sys
picture = cairo.ImageSurface.create_from_png(sys.argv[1])
data, step = bytes(picture.get_data()), picture.get_stride()
print(sum(data[y * step + x * 4:y * step + x * 4 + 3] == b"\x20\x20\xd0" for y in range(180, 225) for x in range(200, 300)) > 60)' "$file")" True
    check "it takes the place of the old one, for its owner alone" "$(stat -c %a "$file") $(count)" "600 1"
    check "with nothing but pixels" "$(python3 -I -c 'import struct, sys
data, at, kinds = open(sys.argv[1], "rb").read(), 8, []
while at < len(data):
    size, kind = struct.unpack(">I4s", data[at:at + 8])
    kinds += [kind.decode()] if kind.decode() not in kinds else []
    at += size + 12
print(*kinds)' "$file")" "IHDR IDAT IEND"
    check "the clipboard has the new one" "$(wl-paste --type image/png | cmp - "$file" && echo same)" same
    type -M ctrl -k z -m ctrl -M ctrl -k z -m ctrl -M ctrl -k z -m ctrl
    type c; draw 100 50 300 250
    type -M ctrl s -m ctrl; sleep 1.5
    check "a cut, after undoing three" "$(file -b "$file" | grep -o '[0-9]* x [0-9]*') $(colour "$file" 90 40) $(colour "$file" 89 60)" "200 x 200 000000 30a0c0"
    check "what was undone is gone" "$(colour "$file" 10 150)" 30a0c0
    type -k Escape; wait_for 0 opened
    check "saved, it closes at once" "$(opened)" 0
    check "and leaves nothing in memory" "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'mgem-screenshot*')" ""
    check "without complaints" "$(complaints /tmp/editor.log)" "" ;;
notice)
    window one "#204060" 200 150 500 300
    mgem-screenshot part & choosing; type -k Return; wait_for 1 layer mgem-notices; sleep 0.8
    grim /tmp/notice.png
    point 1100 70; click; wait_for 1 opened; sleep 1.5
    check "a click on the notice opens the picture" "$(opened) $(hyprctl -j activewindow | jq -r .title | grep -c "$(basename "$(newest)")")" "1 1"
    grim /tmp/opened.png
    check "and the helper is gone" "$(ps -e -o comm= | grep -c '^mgem-keep-pictu')" 0 ;;
other)
    odd=~/"Pictures/a'; touch hacked; '\$(touch hacked) <b>#%41.png"; picture "$odd"; before="$(sha256sum < "$odd")"
    edit "$odd"
    type u; draw 190 90 270 130
    type -k Escape; sleep 0.8
    check "it asks before it closes" "$(opened)" 2
    grim /tmp/asks.png
    type -k Return; wait_for 0 opened
    check "and saves when told so" "$(opened) $(count) $(colour "$(newest)" 230 110)" "0 1 000000"
    check "the picture itself stays" "$(sha256sum < "$odd")" "$before"
    check "its name is only a name" "$(find / -name hacked 2> /dev/null)" ""
    file="$folder/two.png"; picture "$file"
    edit "$file"
    type u; draw 190 90 270 130
    chmod 500 "$folder"
    type -M ctrl s -m ctrl; sleep 1.5
    check "one that cannot be saved stays open, and as it was" "$(opened) $(colour "$file" 230 110)" "1 ffff00"
    chmod 700 "$folder"
    type -M ctrl s -m ctrl; sleep 1.5
    check "until it can be" "$(colour "$file" 230 110)" 000000
    kill -KILL "$(processes apps/screenshot.qml)"; sleep 0.5
    check "killed, it leaves nothing either" "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'mgem-screenshot*')" ""
    echo nothing > /tmp/broken.png
    mgem-screenshot /tmp/broken.png & wait_for 1 opened; sleep 2
    type u; type -k Right -k Return -M ctrl s -m ctrl; sleep 1
    check "of one that is no picture nothing is saved" "$(opened) $(count)" "1 2"
    type -k Escape; wait_for 0 opened
    python3 -I -c 'import cairo; cairo.ImageSurface(cairo.FORMAT_RGB24, 20000, 40).write_to_png("/tmp/long.png")'
    mgem-screenshot /tmp/long.png & wait_for 1 opened; sleep 2.5
    grim /tmp/long-shown.png
    type u; type -k Right -k Return -M ctrl s -m ctrl; sleep 1
    check "one that is too large is not made smaller" "$(opened) $(count)" "1 2"
    type -k Escape
    mgem-screenshot /tmp/none.png 2> /dev/null
    check "one that is not there is told" "$?" 1 ;;
*)
    sed -n '4,/^set/s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
exit "$failed"
