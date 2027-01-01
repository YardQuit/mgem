#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks pictures of the screen in a real MGEM session, as screen_tools.sh says. The parts do not depend on each other:
#   screenshot.sh keys      the three keys, the very pixels, the file, the clipboard and the notice
#   screenshot.sh choose    a part by mouse and keyboard, and leaving
#   screenshot.sh dimmed    windows that are dimmed have their own colours in a picture, and how long they are bright;
#                           with NO_FRAME=1 too, where Hyprland dims them by itself
#   screenshot.sh still     the screen stands still, two presses at once, and a program that is killed
#   screenshot.sh hangs     a program that hangs, a second press, and a script that is killed
#   screenshot.sh again     a second press after the choice, and which program it ends
#   screenshot.sh secret    a locked screen, a question for a password, and windows that are not to be seen
#   screenshot.sh asking    the windows of other programs that ask for a password
#   screenshot.sh facts     an answer of Hyprland from before the lock, and none at all
#   screenshot.sh wait      the seconds before it, and the lock or a question that comes in them
#   screenshot.sh folders   a folder that is missing, a link or closed, a full disk and no clipboard
#   screenshot.sh screens   a second screen with another scale, and one that goes while a part is chosen
#   screenshot.sh edit      cutting, drawing, writing and covering up, undone and saved
#   screenshot.sh replaced  which file is replaced, what is left of the old one, and no clipboard
#   screenshot.sh notice    a click on the notice opens the picture
#   screenshot.sh other     a picture that is not one of the screen, one that cannot be saved, and closing
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/screen_tools.sh"
folder=~/Pictures/Screenshots
count() { find "$folder" -maxdepth 1 -name '*.png' 2> /dev/null | wc -l; }
newest() { find "$folder" -maxdepth 1 -name '*.png' -printf '%T@ %p\n' | sort -n | tail -1 | cut -d' ' -f2-; }
# Compares a picture with a part of another, "left,top,width,height", and says how large it is and how many pixels
# differ.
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
# Whether the four edges of a picture of a window are Hyprland's line, by the middle of each: it has one colour, and
# what is inside of it another.
edges() {
    python3 -I - "$1" <<'P'
import cairo, sys
picture = cairo.ImageSurface.create_from_png(sys.argv[1])
data, step = bytes(picture.get_data()), picture.get_stride()
wide, high = picture.get_width(), picture.get_height()
at = lambda x, y: data[y * step + x * 4:y * step + x * 4 + 3]
x, y = wide // 3, high // 2
found = [at(x, 0), at(wide - 1, y), at(x, high - 1), at(0, y)]
inside = [at(x, 2), at(wide - 3, y), at(x, high - 3), at(2, y)]
print(*("line" if edge == found[0] and edge != inner else edge.hex() for edge, inner in zip(found, inside)))
P
}
draw() { drag $((left + $1)) $((top + $2)) $((left + $3)) $((top + $4)); sleep 0.3; }
opened() { windows mgem-screenshot; }
gone() { # nothing of a picture is left
    check "nothing of it is left${1:+ $1}" \
        "$(capture) $(layer mgem-capture) $(ls "$XDG_RUNTIME_DIR" | grep -c '^mgem-capture$')" "0 0 0"
}

case "${1:-}" in
keys)
    one
    point 1270 710; sleep 0.5
    grim /tmp/all.png
    type -M logo -k Print -m logo; wait_for 1 count; sleep 0.7
    check "Super+Print has the very pixels of the screen" "$(compare "$(newest)" /tmp/all.png 0,0,1280,720)" \
        "1280x720, 0 differ"
    check "only the person can read it" "$(stat -c %a "$(newest)") $(stat -c %a "$folder")" "600 700"
    check "it has a name with the time" "$(basename "$(newest)" | sed 's/[0-9]/0/g')" \
        "screenshot_0000-00-00_00-00-00.png"
    check "the clipboard has it" "$(wl-paste --type image/png | cmp - "$(newest)" && echo same)" same
    check "there is a notice" "$(layer mgem-notices)" 1
    gone
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "title:^one$" }))' > /dev/null
    # The notice has to be gone.
    sleep 8; grim /tmp/all.png
    IFS=, read -r x y w h < <(place one)
    around="$(hyprctl repl 'return mgem.pictures.seen()' |
        jq -r '.windows[] | select(.used) | .around | map(round) | join(" ")')"
    read -r left above right below <<< "$around"
    type -M shift -k Print -m shift; wait_for 2 count; sleep 0.5
    check "Shift+Print has the window with its frame" "$(compare "$(newest)" /tmp/all.png \
        $((x - left)),$((y - above)),$((w + left + right)),$((h + above + below)))" \
        "$((w + left + right))x$((h + above + below)), 0 differ"
    echo '{"screenshotFrame": false}' > "$settings"; sleep 1.5
    mgem-screenshot window & wait_for 3 count; sleep 0.5
    check "or without" "$(compare "$(newest)" /tmp/all.png "$x,$y,$w,$h")" "${w}x$h, 0 differ"
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ workspace = 5 }))' > /dev/null; sleep 0.5
    mgem-screenshot window & sleep 2.5
    check "without a window there is no picture" "$(count)" 3
    gone ;;
choose)
    one
    point 1270 710; sleep 0.3; grim /tmp/all.png
    type -k Print; choosing
    check "Print lets one choose, on one screen" "$(layer mgem-capture)" 1
    grim /tmp/veil.png
    check "the rest is darker" \
        "$([ "$(colour /tmp/veil.png 1000 600)" != "$(colour /tmp/all.png 1000 600)" ] && echo darker)" darker
    drag 100 100 400 350; wait_for 1 count; sleep 0.5
    check "a part that is drawn" "$(compare "$(newest)" /tmp/all.png 100,100,300,250)" "300x250, 0 differ"
    gone
    sleep 8
    mgem-screenshot part 2> /tmp/part.log & choosing
    point 400 300; grim /tmp/veil.png
    check "the window under the pointer is bright" "$(colour /tmp/veil.png 600 400) $(colour /tmp/veil.png 220 130)" \
        "204060 $(colour /tmp/all.png 220 130)"
    click; wait_for 2 count; sleep 0.5
    IFS=, read -r x y w h < <(place one)
    check "a click takes the window there" \
        "$(compare "$(newest)" /tmp/all.png "$((x - 1)),$((y - 29)),$((w + 2)),$((h + 47))")" \
        "$((w + 2))x$((h + 47)), 0 differ"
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
dimmed)
    # The colours in a picture of a window, of one behind a question and of the one in use.
    seen() { # seen PICTURE [LEFT TOP]
        local place left="${2:-0}" top="${3:-0}" found=()
        for place in "150 550" "500 550" "900 550"; do
            found+=("$(colour "$1" $((${place% *} - left)) $((${place#* } - top)))")
        done
        echo "${found[*]}"
    }
    now() { grim /tmp/now.png; seen /tmp/now.png; }
    echo '{"depth": [{"name": "light", "others": 30, "behind": 40}]}' > "$settings"; sleep 1.5
    window far "#204060" 40 420 250 250 -o hide_window_decorations=yes
    hyprctl eval "hl.dispatch(hl.dsp.exec_cmd([[python3 $(dirname "$0")/depth.py window main 20a040 300 250 modal]]))" \
        > /dev/null; sleep 2
    hyprctl eval 'hl.dispatch(hl.dsp.window.move({ window = "title:^main$", x = 350, y = 420 }))
        hl.dispatch(hl.dsp.window.move({ window = "title:^main-ask$", x = 400, y = 150 }))' > /dev/null
    window used "#a01020" 750 420 300 250 -o hide_window_decorations=yes
    point 1270 710; sleep 0.5
    true="204060 20a040 a01020"
    dim="$(now)"
    check "two of the windows are dimmed" \
        "$([ "${dim% *}" != "${true% *}" ] && [ "${dim%% *}" != 204060 ] && echo "${dim##* }")" a01020
    for round in 1 2 3 4 5; do
        mgem-screenshot screen & wait_for "$round" count; sleep 0.2
        check "the whole screen has the true colours, time $round" "$(count) $(seen "$(newest)")" "$round $true"
        check "and the windows are dimmed again, time $round" "$(now)" "$dim"
    done
    mgem-screenshot part & choosing
    drag 20 400 1100 690; wait_for 6 count; sleep 0.3
    check "a part has them" "$(count) $(seen "$(newest)" 20 400)" "6 $true"
    mgem-screenshot part & choosing; point 150 550; click; wait_for 7 count; sleep 0.3
    check "and a window that is clicked" "$(count) $(colour "$(newest)" 100 100)" "7 204060"
    check "the windows are dimmed again" "$(now)" "$dim"
    hyprctl eval 'hl.config({ animations = { enabled = true } })' > /dev/null; sleep 0.3
    mgem-screenshot screen & wait_for 8 count; sleep 0.2
    check "also where changes are animated" "$(count) $(seen "$(newest)")" "8 $true"
    sleep 1.5
    check "which goes on" "$(now) $(hyprctl repl 'return hl.get_config("animations.enabled")')" "$dim true"
    hyprctl eval 'hl.config({ animations = { enabled = false } })' > /dev/null
    mkdir /tmp/late
    printf '#!/bin/sh\ncase "$*" in *undimmed*) sleep 1 ;; esac\nexec %s "$@"\n' "$(command -v hyprctl)" > /tmp/late/hyprctl
    chmod +x /tmp/late/hyprctl
    PATH="/tmp/late:$PATH" mgem-screenshot screen & wait_for 9 count; sleep 0.2
    check "and where Hyprland answers late" "$(count) $(seen "$(newest)")" "9 $true"
    # Somebody who is killed while a picture is taken.
    first="$(hyprctl repl 'return mgem.pictures.undimmed()')"; sleep 0.2
    check "a picture that is being taken has them bright" "$(now)" "$true"
    second="$(hyprctl repl 'return mgem.pictures.undimmed()')"
    hyprctl eval "mgem.pictures.dimmed($first)" > /dev/null; sleep 0.2
    check "for as long as another is" "$(now)" "$true"
    sleep 5.5
    check "but not for longer than some seconds" "$(now) $((second - first))" "$dim 1"
    hyprctl repl 'return mgem.pictures.undimmed()' > /dev/null
    hyprctl reload > /dev/null; sleep 1
    check "nor after the config was read again" "$(now)" "$dim"
    # What is chosen for a recording is shown as it will be recorded.
    mgem-screenshot record part & choosing; grim /tmp/veil.png
    type -k Escape; wait_for 0 capture
    point 1270 710; sleep 0.5
    mgem-screenshot part & choosing; grim /tmp/veil-true.png
    type -k Escape; wait_for 0 capture
    check "a part for a recording is chosen on the screen as it is" \
        "$([ "$(colour /tmp/veil.png 150 550)" != "$(colour /tmp/veil-true.png 150 550)" ] && echo dimmer)" dimmer
    gone ;;
still)
    one
    type -k Print; choosing
    hyprctl eval 'hl.dispatch(hl.dsp.window.move({ window = "title:^one$", x = 700, y = 400 }))' > /dev/null; sleep 0.5
    grim /tmp/veil.png
    drag 300 200 400 300; wait_for 1 count; sleep 0.5
    check "what has moved since is where it was" "$(colour "$(newest)" 50 50)" 204060
    # All of a part, as whichever comes first is the one that is there.
    mgem-screenshot part & mgem-screenshot part & mgem-screenshot part & choosing; sleep 1
    check "of three at once one is there" "$(capture) $(layer mgem-capture)" "1 1"
    kill -KILL "$(processes apps/capture.qml)"; sleep 0.7
    grim /tmp/thawed.png
    check "when its program is killed the screen goes on" "$(layer mgem-capture) $(colour /tmp/thawed.png 750 450)" \
        "0 204060"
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
hangs)
    one
    mgem-screenshot part & script=$!; choosing; sleep 2
    type -k Print; wait_for 0 capture; sleep 0.5
    check "a second press ends it" "$(layer mgem-capture) $(count) $(notices)" "0 0 0"
    gone "then"
    mgem-screenshot part & choosing; sleep 2
    kill -STOP "$(processes apps/capture.qml)"; sleep 0.3
    type -k Print; sleep 2.5
    check "also when it hangs" "$(capture) $(layer mgem-capture)" "0 0"
    gone "of what hung"
    mgem-screenshot part & script=$!; choosing
    kill -STOP "$(processes apps/capture.qml)"
    check "it hangs for a while" "$(sleep 2; capture)" 1
    wait_for 0 capture; wait_for 0 capture; sleep 0.7
    check "without a press it ends as well" "$(capture) $(layer mgem-capture)" "0 0"
    check "and that is told" "$(told)" "No picture The program for pictures of the screen has failed."
    gone "of that"
    mgem-screenshot part & script=$!; choosing
    kill -STOP "$(processes apps/capture.qml)"; kill "$script"; sleep 2
    check "told to end, the script ends it too" "$(capture) $(layer mgem-capture)" "0 0"
    gone "of the script"
    mgem-screenshot part & script=$!; choosing
    kill -KILL "$script"; sleep 0.5; wait_for 0 capture; sleep 1
    check "when the script is killed nothing stays" "$(capture) $(layer mgem-capture)" "0 0"
    gone "of the killed one"
    mgem-screenshot part & choosing; type -k Return; wait_for 1 count
    check "and the next one is as ever" "$(count)" 1
    # Five minutes of choosing are enough.
    sed 's/300 + MGEM_DELAY/3 + MGEM_DELAY/' "$(command -v mgem-screenshot)" > /tmp/short; chmod +x /tmp/short
    /tmp/short part 2> /dev/null & choosing; sleep 6.5
    check "there is an end to choosing" "$(capture) $(layer mgem-capture)" "0 0"
    check "and that is told too" "$(told)" "No picture It took longer than five minutes." ;;
again)
    # As the key does it. A press while another one runs ends at once.
    press() { timeout 2 mgem-screenshot part; }
    one
    mgem-screenshot part & choosing; sleep 2
    type -k Return -k Print; sleep 3
    check "a press right after the choice does not end it" "$(count) $(layer mgem-capture)" "1 0"
    # As it is while the pixels of a large screen are written.
    mgem-screenshot part & choosing; sleep 2
    echo chosen > "$XDG_RUNTIME_DIR/mgem-capture/part"
    press; sleep 1.5
    check "nor before the pixels are there" "$(capture) $(layer mgem-capture)" "1 1"
    rm "$XDG_RUNTIME_DIR/mgem-capture/part"
    press; wait_for 0 capture; sleep 0.5
    check "but before the choice it does" "$(capture) $(count)" "0 1"
    # A clipboard that takes its time keeps the helper from being ready.
    mkdir /tmp/slow; printf '#!/bin/sh\nsleep 3\nexec %s "$@"\n' "$(command -v wl-copy)" > /tmp/slow/wl-copy
    chmod +x /tmp/slow/wl-copy
    PATH="/tmp/slow:$PATH" mgem-screenshot screen & wait_for 2 count
    press; code=$?
    check "none begins before that one is saved and copied" "$code $(capture) $(count)" "0 0 2"
    sleep 3
    mgem-screenshot screen & wait_for 3 count
    check "and then one does, whatever waits for a click" "$(count)" 3
    sleep 1
    # What an earlier run may have left in the lock is the number of another program of MGEM by now.
    mgem-screenshot & wait_for 1 opened
    echo "$(processes apps/screenshot.qml) 1" > "$XDG_RUNTIME_DIR/mgem-capture.lock"
    flock "$XDG_RUNTIME_DIR/mgem-capture.lock" sleep 4 & sleep 0.5
    press; sleep 1.5
    check "it ends no other program" "$(opened)" 1 ;;
secret)
    # None of these is to have anything to show, which would wait for an answer.
    try_all() { for way in screen part window; do timeout 6 mgem-screenshot "$way"; done; sleep 1.5; }
    one
    question
    try_all
    check "none while a password is asked for" "$(count)" 0
    check "which a notice says" "$(told)" "No picture A password is asked for."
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
    question mgem-dim
    try_all
    check "none while the screens go off" "$(count) $(told)" "0 No picture The screens are going off."
    kill "$question"; wait_for 0 layer mgem-dim
    # Those of the tries before can still be on their way.
    sleep 2; before="$(notices)"
    mgem-screenshot part & choosing
    mgem-lock wait; sleep 1
    check "so does the lock" "$(hyprctl -j locked | jq .locked) $(count)" "true 0"
    gone "under the lock"
    try_all
    check "none of a locked screen, and no word" "$(count) $(notices)" "0 $before"
    type "open sesame" -k Return; sleep 1.5
    check "it opens" "$(hyprctl -j locked | jq .locked)" false
    hyprctl eval 'hl.window_rule({ match = { title = "^one$" }, no_screen_share = true })' > /dev/null; sleep 0.7
    mgem-screenshot screen & wait_for 1 count; sleep 0.5
    IFS=, read -r x y w h < <(place one)
    check "a window that asks not to be seen is black" "$(colour "$(newest)" $((x + 50)) $((y + 50)))" 000000 ;;
asking)
    pink() { # how many points of that colour another program sees
        sleep 0.3; grim /tmp/all.png
        python3 -I -c 'import cairo
picture = cairo.ImageSurface.create_from_png("/tmp/all.png")
print(bytes(picture.get_data()).count(b"\xff\x00\xff\xff") > 1000)'
    }
    for class in pinentry pinentry-gtk pinentry-gtk-2 pinentry-gnome3 pinentry-qt pinentry-qt5 org.gnupg.pinentry-qt \
        Pinentry-gtk-2 gcr-prompter Gcr-prompter org.gnome.keyring.SystemPrompter ksshaskpass org.kde.ksshaskpass \
        org.kde.polkit-kde-authentication-agent-1 polkit-kde-authentication-agent-1 \
        polkit-gnome-authentication-agent-1 Polkit-gnome-authentication-agent-1 PINENTRY; do
        window "$class" "#ff00ff" 200 150 500 300 --class "$class"
        check "$class is not seen" "$(hyprctl -j activewindow | jq -r .class) $(pink)" "$class False"
        kill $!; wait_for "" place "$class"
    done
    window other "#ff00ff" 200 150 500 300 --class my-pinentry-notes
    check "while others are" "$(pink)" True ;;
facts)
    one
    # In the place of hyprctl: it is slow, and says what was so when it was called.
    mkdir /tmp/slow
    cat > /tmp/slow/hyprctl <<'H'
#!/bin/sh
read -r locked < /tmp/locked
sleep 0.7
case "$*" in *locked*) echo "{\"locked\": $locked}" ;; *) echo '{"closed": "", "screen": "ONE", "windows": []}' ;; esac
H
    chmod +x /tmp/slow/hyprctl
    cat > /tmp/facts.qml <<'Q'
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Hyprland
ShellRoot {
    ScreenFacts {
        id: facts
        onTold: { console.warn("SAID told"); Qt.quit() }
        onClosed: why => { console.warn("SAID", why); Qt.quit() }
    }
    // The first look has begun by then, and is from before the lock.
    Timer { interval: 900; running: true; onTriggered: lock.running = true }
    Process { id: lock; command: ["sh", "-c", "echo $AFTER > /tmp/locked"]; onExited: facts.ask() }
}
Q
    for after in true false; do
        echo false > /tmp/locked
        AFTER=$after PATH="/tmp/slow:$PATH" QML_IMPORT_PATH=/usr/share/mgem/qml timeout 10 \
            quickshell --path /tmp/facts.qml 2>&1 | grep -o 'SAID.*' | head -1 >> /tmp/answers
    done
    check "an answer from before the question does not count" "$(paste -sd, /tmp/answers)" "SAID locked,SAID told"
    printf '#!/bin/sh\nexit 1\n' > /tmp/slow/hyprctl
    PATH="/tmp/slow:$PATH" mgem-screenshot screen
    sleep 1.5
    check "without an answer there is none" "$(count)" 0
    check "and that is told" "$(told)" "No picture Hyprland does not say whether there may be one."
    printf '#!/bin/sh\nexec sleep 60\n' > /tmp/slow/hyprctl
    PATH="/tmp/slow:$PATH" mgem-screenshot screen
    check "nor when it does not come" "$(count)" 0
    mgem-screenshot screen & wait_for 1 count
    check "what still hangs then is not in the way" "$(count)" 1 ;;
wait)
    one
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
    one
    mkdir -p ~/elsewhere ~/Pictures; ln -s ~/elsewhere "$folder"
    mgem-screenshot screen > /tmp/path 2> /dev/null & sleep 2.5
    check "a link to a folder is followed" "$(find ~/elsewhere -name '*.png' | wc -l)" 1
    rm "$folder"; ln -s ~/nowhere "$folder"
    mgem-screenshot screen > /tmp/path 2> /tmp/said; sleep 0.5
    check "one that leads nowhere is not filled in" \
        "$([ -e ~/nowhere ] && echo made)$(grep -c 'is no folder' /tmp/said)" 1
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
    one
    hyprctl output create headless SECOND > /dev/null
    hyprctl eval 'hl.monitor({
        output = "SECOND", mode = "1600x900@60", position = "1280x0", scale = 1.25 })' > /dev/null
    sleep 1.5
    # The mouse is that of a window as large as the first screen, and cannot leave it.
    there() { hyprctl eval 'hl.dispatch(hl.dsp.focus({ monitor = "SECOND" }))' > /dev/null; sleep 0.5; }
    there
    # The menu bar still changes for a moment after that, longer on a busy computer.
    for _ in $(seq 20); do
        grim -o SECOND /tmp/second.png; sleep 0.3; grim -o SECOND /tmp/later.png
        cmp -s /tmp/second.png /tmp/later.png && break
    done
    type -M logo -k Print -m logo; wait_for 1 count; sleep 0.5
    check "the screen in use, at its own scale" "$(compare "$(newest)" /tmp/second.png 0,0,1600,900)" \
        "1600x900, 0 differ"
    sleep 8; there
    type -k Print; wait_for 2 layer mgem-capture; sleep 0.5
    type -k Right -M shift -k Left -m shift -k Return; wait_for 2 count; sleep 0.5
    check "a part of it has its pixels" "$(compare "$(newest)" /tmp/second.png 400,225,790,450)" "790x450, 0 differ"
    # The window with its frame has Hyprland's line at its very edge on all sides, wherever it lies between two pixels.
    sleep 8; there
    window two "#204060" 1400 200 401 301
    n=2
    for at in "1400 200" "1401 201" "1402 202" "1403 203"; do
        hyprctl eval "hl.dispatch(hl.dsp.window.move({
            window = 'title:^two\$', x = ${at% *}, y = ${at#* } }))" > /dev/null
        sleep 0.7
        mgem-screenshot window & n=$((n + 1)); wait_for "$n" count; sleep 0.3
        check "its line is around a window at $at" "$(edges "$(newest)")" "line line line line"
        sleep 1.1
    done
    kill $!; sleep 8; there
    type -k Print; wait_for 2 layer mgem-capture; sleep 0.5
    hyprctl output remove SECOND > /dev/null; sleep 1
    check "the other stays when one goes" "$(layer mgem-capture)" 1
    type -k Return; wait_for 7 count; sleep 0.5
    check "and has the keyboard" "$(file -b "$(newest)" | grep -o '1280 x 720')" "1280 x 720"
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
    check "what is covered is solid" \
        "$(for at in "190 90" "269 129" "230 110"; do colour "$file" $at; done | paste -sd' ')" "000000 000000 000000"
    check "to its edge" \
        "$(for at in "189 110" "270 110" "230 89" "230 130"; do colour "$file" $at; done | paste -sd' ')" \
        "30a0c0 30a0c0 30a0c0 30a0c0"
    check "the arrow and the line are there" "$(colour "$file" 60 200) $(colour "$file" 60 250)" "d02020 d02020"
    check "and the text" "$(python3 -I -c 'import cairo, sys
picture = cairo.ImageSurface.create_from_png(sys.argv[1])
data, step = bytes(picture.get_data()), picture.get_stride()
print(sum(data[y * step + x * 4:y * step + x * 4 + 3] == b"\x20\x20\xd0"
    for y in range(180, 225) for x in range(200, 300)) > 60)' "$file")" True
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
    check "a cut, after undoing three" \
        "$(file -b "$file" | grep -o '[0-9]* x [0-9]*') $(colour "$file" 90 40) $(colour "$file" 89 60)" \
        "200 x 200 000000 30a0c0"
    check "what was undone is gone" "$(colour "$file" 10 150)" 30a0c0
    type -k Escape; wait_for 0 opened
    check "saved, it closes at once" "$(opened)" 0
    check "and leaves nothing in memory" "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'mgem-screenshot*')" ""
    check "without complaints" "$(complaints /tmp/editor.log)" "" ;;
replaced)
    # Covers the yellow box and saves.
    cover() { edit "$1"; type u; draw 190 90 270 130; type -M ctrl s -m ctrl; sleep 2; }
    leave() { type -k Escape; wait_for 0 opened; }
    leave_saving() { type -k Escape; sleep 0.8; type -k Return; wait_for 0 opened; }
    cache=~/.cache/thumbnails; mkdir -p "$cache/large" "$cache/normal" ~/.cache/mgem/pictures
    small() { # small URI: where other programs keep the small picture of it
        printf '%s' "$1" | md5sum | cut -d' ' -f1
    }
    shown() { # shown FILE SIZE: as a file window has it read
        python3 -I /usr/share/mgem/qml/Mgem/Pictures/read.py "file://$1" ~/.cache/mgem/pictures "$2" "$2" fit
    }
    file="$folder/a b.png"; other="$folder/c.png"; picture "$file"; picture "$other"
    uri="file://$folder/a%20b.png"
    touch "$cache"/{large,normal}/"$(small "$uri").png" "$cache/normal/$(small "file://$other").png"
    mine="$(shown "$folder/a%20b.png" 150) $(shown "$folder/a%20b.png" 90)"; theirs="$(shown "$other" 150)"
    check "there are small pictures" "$(printf '%s\n' "${mine% *}" "${mine#* }" "$theirs" | xargs ls | wc -l)" 3
    cover "$file"; leave
    check "a covered one leaves none" \
        "$(ls $mine 2> /dev/null | wc -l) $(ls "$cache"/*/"$(small "$uri").png" 2> /dev/null | wc -l)" "0 0"
    check "those of others stay" "$(ls "$theirs" "$cache"/*/"$(small "file://$other").png" | wc -l)" 2
    # The picture at the end of a link can be the only one there is.
    mkdir -p ~/elsewhere; picture ~/elsewhere/only.png; ln -s ~/elsewhere/only.png "$folder/link.png"
    before="$(sha256sum < ~/elsewhere/only.png)" had="$(count)"
    cover "$folder/link.png"
    check "one elsewhere stays, with a link to it here" "$(sha256sum < ~/elsewhere/only.png)" "$before"
    check "and the new one is beside the others" "$(count) $(colour "$(newest)" 230 110)" "$((had + 1)) 000000"
    type u; draw 20 20 60 60; type -M ctrl s -m ctrl; sleep 2
    check "saved again it is the same one" "$(count) $(colour "$(newest)" 30 30)" "$((had + 1)) 000000"
    leave
    # A TIFF can have more pages than the one that is seen here, so it stays.
    picture /tmp/page.png
    python3 -I -c 'import gi, sys
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf
GdkPixbuf.Pixbuf.new_from_file("/tmp/page.png").savev(sys.argv[1], "tiff", [], [])' "$folder/pages.tiff"
    before="$(sha256sum < "$folder/pages.tiff")"
    cover "$folder/pages.tiff"
    check "one of another kind stays beside the new one" "$(sha256sum < "$folder/pages.tiff") $(
        colour "$folder/pages.png" 230 110)" "$before 000000"
    type u; draw 20 20 60 60; leave_saving
    check "saved again, there is nothing to say of it" "$(opened)" 0
    picture "$folder/going.png"; had="$(count)"
    edit "$folder/going.png"; rm "$folder/going.png"
    type u; draw 190 90 270 130; type -M ctrl s -m ctrl; sleep 2
    check "one that has gone meanwhile is saved as a new one" "$(count) $(colour "$(newest)" 230 110)" "$had 000000"
    leave
    # The trash has files without a path.
    picture ~/thrown.png; gio trash ~/thrown.png; had="$(count)"
    cover "$(gio list -u trash:/// | head -1)"
    check "so is one in the trash" "$(count) $(colour "$(newest)" 230 110)" "$((had + 1)) 000000"
    leave
    rm -r "$folder"; mkdir ~/real; ln -s ~/real "$folder"; picture ~/real/two.png
    cover "$folder/two.png"; leave
    check "in a folder that is a link one is replaced" "$(ls ~/real) $(colour ~/real/two.png 230 110)" "two.png 000000"
    # Without a clipboard the one that was copied before is not to stay there.
    mkdir /tmp/none
    printf '#!/bin/sh\n[ "$1" != --clear ] || exec %s --clear\nexit 1\n' "$(command -v wl-copy)" > /tmp/none/wl-copy
    chmod +x /tmp/none/wl-copy
    picture ~/real/three.png; wl-copy --type image/png < ~/real/three.png
    PATH="/tmp/none:$PATH" cover ~/real/three.png
    check "what was copied uncovered is gone" \
        "$(wl-paste --list-types 2>&1 | grep -c image/png) $(colour ~/real/three.png 230 110)" "0 000000"
    type u; draw 20 20 60 60; type -k Escape; sleep 0.8; type -k Return; sleep 2
    check "saved while it closes it stays, to say so" "$(opened) $(colour ~/real/three.png 30 30)" "1 000000"
    leave
    check "and closes then" "$(opened)" 0 ;;
notice)
    one
    mgem-screenshot part & choosing; type -k Return; wait_for 1 layer mgem-notices; sleep 0.8
    grim /tmp/notice.png
    point 1100 70; click; wait_for 1 opened; sleep 1.5
    check "a click on the notice opens the picture" \
        "$(opened) $(hyprctl -j activewindow | jq -r .title | grep -c "$(basename "$(newest)")")" "1 1"
    grim /tmp/opened.png
    helpers() { cat /proc/[0-9]*/comm 2> /dev/null | grep -c '^mgem-keep-pictu'; }
    check "and the helper is gone" "$(helpers)" 0
    type -k Escape; sleep 1
    mgem-screenshot screen 2> /dev/null & wait_for 2 count; sleep 1
    check "one waits for a click" "$(helpers)" 1
    mgem-screenshot screen 2> /dev/null & wait_for 3 count; sleep 1
    check "after the next picture it is still one" "$(helpers)" 1 ;;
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
    # When the script is killed with its window and the flock that waits for both, nobody is left to take the folder away
    # until the next one starts. Only windows with a picture to draw on can be several.
    mgem-screenshot "$odd" & script=$!; wait_for 1 opened
    mgem-screenshot "$odd" & script="$script $!"; wait_for 2 opened
    left="$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'mgem-screenshot.*' | wc -l)"
    first="${script% *}"
    kill -KILL $(cat "/proc/$first/task/$first/children") "$first"; sleep 0.5
    mgem-screenshot "$odd" & wait_for 2 opened; sleep 0.5
    check "what a killed one has left goes with the next, that of one in use stays" \
        "$left $(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'mgem-screenshot.*' | wc -l)" "2 2"
    kill ${script#* } $!; wait_for 0 opened
    # One that is slow to take its lock, while another starts.
    mkdir /tmp/slow
    printf '#!/bin/sh\n[ "$*" != 8 ] || sleep 2\nexec %s "$@"\n' "$(command -v flock)" > /tmp/slow/flock
    chmod +x /tmp/slow/flock
    PATH="/tmp/slow:$PATH" mgem-screenshot "$odd" & script=$!; sleep 1; mgem-screenshot "$odd" & wait_for 2 opened
    check "a start leaves the folder of another alone" \
        "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'mgem-screenshot.*' | wc -l)" 2
    kill "$script" $!; wait_for 0 opened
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
    type -k Escape; wait_for 0 opened
    # As wide as most graphics cards can draw, but not with the little more that saving needs.
    python3 -I -c 'import cairo, sys
cairo.ImageSurface(cairo.FORMAT_RGB24, 16384, 40).write_to_png(sys.argv[1])' "$folder/wide.png"
    before="$(sha256sum < "$folder/wide.png")"
    mgem-screenshot "$folder/wide.png" & wait_for 1 opened; sleep 2.5
    type u; type -k Right -k Return -M ctrl s -m ctrl; sleep 2
    after="$(file -b "$folder/wide.png" | grep -o '[0-9]* x [0-9]*') $(sha256sum < "$folder/wide.png")"
    check "nor is one that nearly is" "$after" "16384 x 40 $before"
    type -k Escape; sleep 0.5; type -k Escape
    mgem-screenshot /tmp/none.png 2> /dev/null
    check "one that is not there is told" "$?" 1 ;;
*)
    sed -n '4,/^set/s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
exit "$failed"
