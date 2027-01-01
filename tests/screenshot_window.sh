#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the window of Screenshot in a real MGEM session, as screen_tools.sh says: it asks what to take, is away while
# that is taken, and comes back to ask what is to become of it. The parts do not depend on each other:
#   screenshot_window.sh choose    the choices by keyboard and mouse, starting, and Escape while a part is chosen
#   screenshot_window.sh single    started again there is still one window, which comes to the front or back
#   screenshot_window.sh decide    saving, copying, taking again, cancelling, and the question on closing
#   screenshot_window.sh unseen    the window is in no picture: with a delay, animations and two screens
#   screenshot_window.sh memory    where a picture is before it is saved, and what is left of it afterwards
#   screenshot_window.sh killed    the window fails, it, the script or both are killed, and what the next start clears
#   screenshot_window.sh secret    the lock and a question for a password, before and after there is a picture
#   screenshot_window.sh keys      Print and the other keys while the window is there and while it is away
#   screenshot_window.sh edit      changing a picture that is not saved
#   screenshot_window.sh last      the newest picture and the newest recording
#   screenshot_window.sh full      a full memory, a full disk, and a folder that is closed or gone
#   screenshot_window.sh clipboard one that fails or does not answer, and a window closed while it saves or copies
#   screenshot_window.sh record    a recording from the window
#   screenshot_window.sh menus     Edit picture in the window for pictures and in a file window
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
. "$(dirname "${BASH_SOURCE[0]}")/screen_tools.sh"
folder=~/Pictures/Screenshots
count() { find "$folder" -maxdepth 1 -type f -name "${1:-*.png}" 2> /dev/null | wc -l; }
opened() { windows mgem-screenshot; }
front() { hyprctl -j activewindow | jq -r .title; }
# The path of what was taken and is not saved.
held() { find "$XDG_RUNTIME_DIR" -maxdepth 3 -path '*/mgem-screenshot.*/taken/*' -type f; }
holding() { held | wc -l; }
folders() { find "$XDG_RUNTIME_DIR" -maxdepth 1 -name '*mgem-screenshot.*' | wc -l; }
offers() { wl-paste --list-types 2> /dev/null | grep -c -x "$1"; }
gone() {
    check "nothing of it is left${1:+ $1}" "$(opened) $(capture) $(folders) $(holding) $(
        find "$XDG_RUNTIME_DIR" -maxdepth 1 -name mgem-capture | wc -l)" "0 0 0 0 0"
}
begin() { mgem-screenshot 2>> /tmp/window.log & script=$!; wait_for 1 opened; sleep 1; }
# Clicks at a place in the window.
press() {
    local x y
    IFS=, read -r x y _ < <(place Screenshot)
    point $((x + $1)) $((y + $2)); click; sleep "${3:-0.4}"
}
# The buttons, by where they are drawn. A picture that is saved has Close at the end, which moves the others.
cancel() { press 57 355; }
again() { press 157 355; }
edit() { press 320 355; }
copy() { press 387 355 1; }
save() { press 454 355 1; }
tabs() { for _ in $(seq "$1"); do type -k Tab; done; }
# From the window that asks to the one with a picture of the whole screen.
take_screen() {
    press 402 103
    type -k Return; wait_for 0 opened; wait_for 1 opened; sleep 1.2
}
# How many pixels differ in a part of two pictures, "left,top,width,height".
differ() {
    python3 -I - "$@" <<'P'
import cairo, sys
one, other = (cairo.ImageSurface.create_from_png(path) for path in sys.argv[1:3])
left, top, width, height = map(int, sys.argv[3].split(","))
if one.get_width() != other.get_width() or one.get_height() != other.get_height():
    sys.exit(print("another size"))
a, b, step, stride = bytes(one.get_data()), bytes(other.get_data()), one.get_stride(), other.get_stride()
print(sum(a[y * step + x * 4:y * step + x * 4 + 3] != b[y * stride + x * 4:y * stride + x * 4 + 3]
    for y in range(top, top + height) for x in range(left, left + width)))
P
}
# Whether the window says that something is wrong, which has a colour of its own.
says_why() {
    local x y w h
    IFS=, read -r x y w h < <(place Screenshot)
    grim -g "$x,$y ${w}x$h" /tmp/says.png
    # Letters are thin, so few points have the very colour.
    python3 -I -c 'import cairo
data = bytes(cairo.ImageSurface.create_from_png("/tmp/says.png").get_data())
print(sum(red > green + 100 and red > blue + 100 for blue, green, red in zip(data[::4], data[1::4], data[2::4])) > 100)'
}
size_of() { file -b "$1" | grep -o '[0-9]* x [0-9]*' | head -1; }

case "${1:-}" in
choose)
    one
    begin
    grim /tmp/open.png
    IFS=, read -r x y w h < <(place Screenshot)
    check "it is in the middle under the menu bar" "$x $y $w $h" "388 241 504 266"
    type -k Tab; grim /tmp/tabbed.png
    # The green line under "Picture", which is the first that Tab comes to.
    line() { python3 -I -c 'import cairo, sys
picture = cairo.ImageSurface.create_from_png(sys.argv[1]); data, step = bytes(picture.get_data()), picture.get_stride()
left, top = map(int, sys.argv[2:])
def green(x, y):
    blue, green, red = data[y * step + x * 4:y * step + x * 4 + 3]
    return green > red + 50 and green > blue + 50
print(max(sum(green(x, y) for x in range(left + 150, left + 226)) for y in range(top + 74, top + 88)) > 50)' "$1" "$x" "$y"; }
    check "no button has a line under it until Tab is pressed" "$(line /tmp/open.png) $(line /tmp/tabbed.png)" "False True"
    tabs 3; type -k Space; tabs 1; type -k Return; wait_for 0 opened
    wait_for 1 opened; sleep 1
    # It stood on "The screen" by then.
    check "Space chooses, and Return starts without choosing" "$(size_of "$(held)")" "502 x 347"
    check "and it is nowhere but in memory" "$(count) $(offers image/png) $(notices)" "0 0 0"
    cancel; wait_for 0 opened
    gone "after Cancel"
    begin
    press 289 61; press 402 103; press 184 103
    press 364 262; choosing
    check "the mouse chooses and starts too" "$(layer mgem-capture) $(opened)" "1 0"
    type -k Escape; wait_for 1 opened; sleep 1
    IFS=, read -r x y w h < <(place Screenshot)
    check "Escape while choosing brings the window back as it was" "$(opened) $h" "1 296"
    grim /tmp/back.png
    check "with what was chosen" "$(colour /tmp/back.png $((x + 245)) $((y + 61))) $(
        colour /tmp/back.png $((x + 153)) $((y + 103)))" "000000 000000"
    check "and there is nothing to say" "$(says_why)" False
    press 189 61; type -k Return; choosing; drag 100 100 400 350; wait_for 1 opened; sleep 1
    check "a part" "$(size_of "$(held)")" "300 x 250"
    type -k Tab; type -k Escape; sleep 0.8; type -k Escape; sleep 0.4
    check "Escape asks, and once more goes back" "$(opened)" 1
    cancel; wait_for 0 opened
    begin; type -k Escape; wait_for 0 opened
    gone "after Escape"
    # "Close" is the last, so the first that Shift+Tab comes to.
    begin; type -M shift -k Tab -m shift; type -k Return; sleep 2
    gone "after Return on \"Close\""
    # A screen of 640 x 360, on which the window with a picture has less room than it wants.
    hyprctl eval 'hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 2 })' > /dev/null; sleep 1.5
    fits() { place Screenshot | awk -F, '{ print ($2 >= 28 && $2 + $4 <= 360) ? "fits" : $0 }'; }
    begin
    check "on a small screen all of it is seen" "$(fits)" fits
    tabs 5; type -k Space -k Return; wait_for 0 opened; wait_for 1 opened; sleep 1.5
    check "also with a picture" "$(fits) $(holding)" "fits 1"
    kill "$script"; wait_for 0 opened
    check "without complaints" "$(complaints /tmp/window.log)" "" ;;
decide)
    one
    begin; take_screen
    file="$(held)"; name="$(basename "$file")"; cp "$file" /tmp/held.png
    copy
    check "a copy can be pasted, and nothing is saved" "$(wl-paste --type image/png | cmp - "$file" && echo same) $(count)" "same 0"
    type -k Escape; wait_for 0 opened
    gone "after Escape, which does not ask then"
    check "and it can still be pasted" "$(wl-paste --type image/png | cmp - /tmp/held.png && echo same)" same
    wl-copy words
    begin; take_screen
    file="$(held)"; name="$(basename "$file")"; cp "$file" /tmp/held.png
    first="$(grim -g "406,197 468x250" -t ppm - | md5sum)"
    save
    check "saved it has the name of when it was taken" "$(ls "$folder")" "$name"
    check "the very same, for its owner alone" "$(cmp "$folder/$name" /tmp/held.png && echo same) $(stat -c %a "$folder/$name")" "same 600"
    check "the window stays, and shows it still" "$(opened) $([ "$(grim -g "406,197 468x250" -t ppm - | md5sum)" = "$first" ] && echo same)" "1 same"
    check "it is not copied by that" "$(wl-paste) $(offers image/png) $(notices)" "words 0 0"
    press 454 355
    check "the button at the end closes now" "$(opened)" 0
    gone "after Close"
    begin; take_screen; before="$(basename "$(held)")"
    again; wait_for 0 opened; wait_for 1 opened; sleep 1.2
    check "Take again takes the same, and the one before is gone" "$(holding) $(size_of "$(held)") $(
        [ "$(basename "$(held)")" != "$before" ] && echo new) $(count)" "1 1280 x 720 new 1"
    type -M ctrl w -m ctrl; sleep 0.9
    grim "/tmp/asks.png"
    check "closing one that is nowhere asks" "$(opened)" 2
    type -k Return; wait_for 0 opened
    check "and Return saves it" "$(count)" 2
    gone "after that"
    begin; take_screen
    hyprctl eval "hl.dispatch(hl.dsp.window.close({ window = 'title:^Screenshot\$' }))" > /dev/null; sleep 1
    check "closed from outside it comes back and asks" "$(opened)" 2
    # Back, which is beside the answer.
    IFS=, read -r x y w h < <(hyprctl -j activewindow | jq -r '.at + .size | join(",")')
    point $((x + 297)) $((y + 109)); click; sleep 1.2
    check "Back has the window again" "$(opened) $(place Screenshot | cut -d, -f3,4) $(holding)" "1 504,390 1"
    press 14 14 1
    IFS=, read -r x y w h < <(hyprctl -j activewindow | jq -r '.at + .size | join(",")')
    point $((x + 76)) $((y + 109)); click; wait_for 0 opened
    check "and Throw away throws it away" "$(count)" 2
    gone "of that"
    # A copy of the program, whose file is replaced while it runs, as by an update.
    cp -r /usr/share/mgem/apps /tmp/apps
    sed 's|/usr/share/mgem/apps|/tmp/apps|' "$(command -v mgem-screenshot)" > /tmp/mgem-screenshot; chmod +x /tmp/mgem-screenshot
    /tmp/mgem-screenshot 2>> /tmp/window.log & wait_for 1 opened; sleep 1
    take_screen; save
    { cat /tmp/apps/screenshot.qml; echo "// Changed."; } > /tmp/new.qml; mv /tmp/new.qml /tmp/apps/screenshot.qml; sleep 2
    type -k Escape; wait_for 0 opened
    check "a saved one is not asked about after an update of the program" "$(opened) $(count)" "0 3"
    gone "then"
    check "without complaints" "$(complaints /tmp/window.log)" "" ;;
single)
    begin
    window two "#ff00ff" 700 300 300 200
    mgem-screenshot; sleep 0.5
    check "started again, the window that is there comes to the front" "$(opened) $(front) $(folders)" "1 Screenshot 1"
    mgem-screenshot & mgem-screenshot & mgem-screenshot & sleep 1.5
    check "also three times at once" "$(opened) $(folders)" "1 1"
    type -k Return; choosing
    check "no window lies under the choice" "$(opened) $(layer mgem-capture)" "0 1"
    sleep 2; mgem-screenshot; wait_for 1 opened; sleep 1
    check "started while one chooses, it is back" "$(opened) $(capture) $(folders)" "1 0 1"
    take_screen; mgem-screenshot; sleep 0.5
    check "one that has a picture keeps it" "$(opened) $(holding) $(front)" "1 1 Screenshot"
    edit; sleep 1.5; window three "#00ffff" 100 100 200 200; mgem-screenshot; sleep 0.5
    check "and the one that changes it comes to the front" "$(opened) $(holding) $(front | cut -d_ -f1)" "1 1 screenshot"
    type -k Escape; sleep 1.5; cancel; wait_for 0 opened; wait_for 0 folders
    gone
    mgem-screenshot & mgem-screenshot & sleep 2
    check "two at once from nothing are one" "$(opened) $(folders)" "1 1"
    take_screen; copy; type -k Escape; wait_for 0 opened; wait_for 0 folders
    check "what was copied does not keep the next one waiting" "$(offers image/png) $(
        flock -n "$XDG_RUNTIME_DIR/mgem-screenshot-window.lock" echo free)" "1 free"
    begin
    kill -KILL "$(processes apps/screenshot.qml)"; wait_for 0 opened; sleep 1
    begin
    check "after a fault there is one again" "$(opened)" 1
    type -k Escape; wait_for 0 opened; sleep 0.5
    begin; press 289 61; press 402 103; type -k Return; wait_for 0 opened; sleep 3
    mgem-screenshot; sleep 1
    check "while something is recorded none opens, and it is said" "$(opened) $(told | head -1 | cut -d' ' -f1-4)" \
        "0 Something is being recorded"
    mgem-screenshot record screen; wait_for 1 opened; sleep 1
    check "and the recording goes on until it is ended" "$(opened) $(basename "$(held)" | cut -c1-10)" "1 recording_"
    cancel; wait_for 0 opened
    gone ;;
unseen)
    one
    point 1270 710; sleep 0.5; grim /tmp/all.png
    # All but the menu bar, which has a clock.
    where=0,30,1280,690
    begin; take_screen
    check "it is not in the picture" "$(differ "$(held)" /tmp/all.png $where)" 0
    cancel
    hyprctl eval 'hl.config({ animations = { enabled = true } })' > /dev/null
    for leaf in windows windowsOut fade fadeOut layers layersOut fadeLayers fadeLayersOut; do
        hyprctl eval "hl.animation({ leaf = '$leaf', enabled = true, speed = 40, bezier = 'default' })" > /dev/null
    done
    # That windows take their time to go with these is known by another one.
    window two "#ff00ff" 700 300 300 200; sleep 2.5; kill $!; sleep 0.3; grim /tmp/fading.png
    check "others are still to be seen a while after they close" \
        "$([ "$(differ /tmp/fading.png /tmp/all.png 750,350,100,100)" -gt 1000 ] && echo seen)" seen
    sleep 3
    begin; press 402 103; type -k Return; wait_for 0 opened; wait_for 1 opened; sleep 3
    check "nor with animations" "$(differ "$(held)" /tmp/all.png $where)" 0
    again; wait_for 0 opened; wait_for 1 opened; sleep 3
    check "nor the one that shows a picture" "$(differ "$(held)" /tmp/all.png $where)" 0
    cancel; sleep 2.5
    echo '{"screenshotDelay": 2}' > "$settings"; sleep 1
    begin; press 402 103; type -k Return; sleep 1.5
    check "it stays away while the seconds are counted" "$(opened) $(layer mgem-countdown)" "0 1"
    wait_for 1 opened; sleep 3
    check "nor with a delay" "$(differ "$(held)" /tmp/all.png $where)" 0
    cancel
    echo '{}' > "$settings"
    hyprctl output create headless SECOND > /dev/null
    hyprctl eval 'hl.monitor({ output = "SECOND", mode = "1600x900@60", position = "1280x0", scale = 1.25 })' > /dev/null
    sleep 2
    there() { hyprctl eval 'hl.dispatch(hl.dsp.focus({ monitor = "SECOND" }))' > /dev/null; sleep 0.5; }
    there; sleep 2; grim -o SECOND /tmp/second.png
    begin
    check "it opens on the screen in use" "$(hyprctl -j clients | jq -c '.[] | select(.class == "mgem-screenshot") | .monitor')" 1
    # The mouse of a session cannot go there.
    tabs 5; type -k Space; type -k Return; wait_for 0 opened; wait_for 1 opened; sleep 3
    check "nor on another screen" "$(size_of "$(held)") $(differ "$(held)" /tmp/second.png 0,40,1600,860)" "1600 x 900 0"
    check "where it comes back" "$(hyprctl -j clients | jq -c '.[] | select(.class == "mgem-screenshot") | .monitor')" 1 ;;
memory)
    one
    # What others could look into: anything of this that is not for its owner alone.
    open_to_others() { find "$XDG_RUNTIME_DIR"/*mgem-screenshot.* "$XDG_RUNTIME_DIR"/mgem-capture* -perm /077 2> /dev/null | wc -l; }
    (umask 0; exec mgem-screenshot 2>> /tmp/window.log) & wait_for 1 opened; sleep 1
    check "its folder is for one person alone" "$(open_to_others) $(stat -c %a "$XDG_RUNTIME_DIR"/mgem-screenshot.*)" "0 700"
    check "which is in memory" "$(stat -f -c %T "$XDG_RUNTIME_DIR"/mgem-screenshot.*)" tmpfs
    take_screen
    check "so is what was taken" "$(open_to_others) $(stat -c %a "$(held)") $(stat -c %a "$(dirname "$(held)")")" "0 600 700"
    check "of the pixels nothing is left" "$(find "$XDG_RUNTIME_DIR" -name '*.ppm' | wc -l)" 0
    # Neither the home folder nor any other has a file as new as it that could be one, but for icons of programs.
    check "and it is on no disk" "$(find ~ /tmp /var/tmp -newer "$(held)" -type f -size +8k ! -name '*.log' \
        ! -path '*/.cache/mgem/programs/*')" ""
    process="$(processes apps/screenshot.qml)"
    check "a fault of the window leaves nothing on the disk" "$(awk '/core file/ { print $5, $6 }' "/proc/$process/limits") $(
        tr '\0' '\n' < "/proc/$process/environ" | grep -c '^QS_DISABLE_CRASH_HANDLER=1$')" "0 0 1"
    old="$(held)"
    again; wait_for 1 capture
    check "Take again throws it away first" "$([ -e "$old" ] && echo there)" ""
    wait_for 1 opened; sleep 1
    cancel; wait_for 0 opened; sleep 0.3
    gone "after Cancel"
    check "nor the program that waits to clear it" "$(cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ' | grep -c 'flock [^ ]*mgem-screenshot')" 0
    begin; take_screen; copy
    type -k Escape; wait_for 0 opened; sleep 0.3
    check "what keeps the copy has no lock" "$(find /proc/[0-9]*/fd -lname '*mgem-screenshot*' 2> /dev/null | wc -l) $(offers image/png)" "0 1"
    gone "after a copy" ;;
killed)
    one
    window_of() { processes apps/screenshot.qml | head -1; }
    # Ends the window as a fault does, with this signal, and waits for the next.
    fault() {
        local old; old="$(window_of)"; kill "-$1" "$old"
        for _ in $(seq 50); do [ "$(window_of)" = "$old" ] || break; sleep 0.1; done
        wait_for 1 opened; sleep 1.2
    }
    begin; take_screen; cp "$(held)" /tmp/held.png
    fault SEGV
    check "when the window fails it is back with the picture" "$(cmp "$(held)" /tmp/held.png && echo same) $(opened) $(
        place Screenshot | cut -d, -f4) $(notices)" "same 1 390 0"
    again; wait_for 0 opened; wait_for 1 opened; sleep 1.2
    fault KILL
    check "so it is with the next picture" "$(holding) $(opened)" "1 1"
    edit; sleep 1.5; kill -SEGV "$(window_of)"; wait_for 0 folders; sleep 0.7
    gone "when it fails twice with one"
    check "but a notice says so" "$(told | cut -d' ' -f1-2) $(notices)" "Picture lost 1"
    begin; take_screen; edit; sleep 1.5
    fault SEGV
    check "it is back too when the editor fails" "$(holding) $(front)" "1 Screenshot"
    kill "$(window_of)"; wait_for 0 folders
    gone "when the window is told to end"
    begin; take_screen; kill "$script"; wait_for 0 folders
    gone "when the script is told to end"
    begin; take_screen; kill -KILL "$script"; sleep 0.5
    check "when the script is killed the window keeps the picture" "$(opened) $(holding)" "1 1"
    save; type -k Return; wait_for 0 folders
    check "which can still be saved" "$(count)" 1
    gone "then"
    begin; take_screen; save; kill -SEGV "$(window_of)"; wait_for 0 folders; sleep 0.7
    gone "when the window fails with one that is saved"
    check "of which there is nothing to say" "$(count) $(notices)" "2 1"
    begin; press 364 232 0; choosing
    kill -KILL "$script"; type -k Return; wait_for 0 capture; wait_for 0 folders
    gone "when it is killed while a part is chosen"
    # All at once, as the kernel does it when memory runs out, but for the picture.
    begin; take_screen
    guard="$(for one in /proc/[0-9]*; do
        { tr '\0' ' ' < "$one/cmdline"; } 2> /dev/null | grep -q '^flock .*mgem-screenshot' && echo "${one#/proc/}"; done)"
    kill -KILL $guard "$script" "$(window_of)"; sleep 0.7
    check "with all of it killed it stays in memory" "$(opened) $(holding)" "0 1"
    # What only looks like it: a link to a folder, one with a longer name, one without a lock, and a file.
    mkdir ~/mine; touch ~/mine/lock ~/mine/letter; ln -s ~/mine "$XDG_RUNTIME_DIR/mgem-screenshot.abcdef"
    mkdir "$XDG_RUNTIME_DIR"/mgem-screenshot.{notes-of-mine,nolock}; touch "$XDG_RUNTIME_DIR"/mgem-screenshot.{notes-of-mine/lock,afile1}
    # The pixels of a capture that was killed.
    mkdir "$XDG_RUNTIME_DIR/mgem-capture"; echo secret > "$XDG_RUNTIME_DIR/mgem-capture/pixels.ppm"
    begin
    check "the next start clears it" "$(holding) $(ls "$XDG_RUNTIME_DIR" | grep -c '^mgem-capture$')" "0 0"
    check "and nothing that is not certainly its own" "$(ls ~/mine | wc -l) $(readlink "$XDG_RUNTIME_DIR/mgem-screenshot.abcdef") $(
        ls -d "$XDG_RUNTIME_DIR"/mgem-screenshot.{notes-of-mine/lock,nolock,afile1} | wc -l)" "2 $HOME/mine 3"
    take_screen; kept="$(held)"; first="$script"
    mgem-screenshot 2> /dev/null & script=$!; wait_for 2 opened; sleep 0.7
    check "nor what another window has" "$([ -f "$kept" ] && echo there)" there
    kill "$script"; wait_for 1 opened
    mkdir "$XDG_RUNTIME_DIR"/mgem-screenshot.abc123; touch "$XDG_RUNTIME_DIR"/mgem-screenshot.abc123/{lock,secret}
    type -M logo -k Print -m logo; sleep 2
    check "a key clears it too" "$(ls -d "$XDG_RUNTIME_DIR/mgem-screenshot.abc123" 2> /dev/null) $([ -f "$kept" ] && echo there)" " there"
    kill "$first" ;;
secret)
    echo '#ff00ff' > /tmp/pink
    # Whether anything of that colour is seen, or of the picture in the window.
    pink() { grim /tmp/seen.png; python3 -I -c 'import cairo
print(bytes(cairo.ImageSurface.create_from_png("/tmp/seen.png").get_data()).count(b"\xff\x00\xff\xff") > 500)'; }
    window secret "#ff00ff" 200 150 700 400
    begin
    question; sleep 0.5
    press 402 103 0.1; type -k Return; wait_for 0 opened; wait_for 1 opened; sleep 1
    IFS=, read -r x y w h < <(place Screenshot)
    check "while a password is asked for there is none" "$(holding) $h" "0 296"
    # The question is black in pictures, with what is under it.
    kill "$question"; wait_for 0 layer mgem-password; sleep 0.3
    check "and the window says why, not a notice" "$(says_why) $(notices)" "True 0"
    take_screen
    check "then there is one" "$(holding)" 1
    question; sleep 0.5
    again; wait_for 0 opened; wait_for 1 opened; sleep 1
    check "refused the next time, the one before is not shown in its place" "$(holding) $(place Screenshot | cut -d, -f4)" "0 296"
    kill "$question"; wait_for 0 layer mgem-password
    # A part is being chosen when the question comes.
    press 184 103; type -k Return; choosing; question; wait_for 1 opened; sleep 1
    check "a question that comes ends the choice, with nothing" "$(holding) $(opened)" "0 1"
    kill "$question"; wait_for 0 layer mgem-password
    take_screen
    hyprctl eval 'hl.dispatch(hl.dsp.window.close({ window = "title:^secret$" }))' > /dev/null; sleep 0.7
    check "the picture is seen" "$(pink)" True
    mgem-lock wait; sleep 1.2
    check "the lock is over it" "$(hyprctl -j locked | jq .locked) $(pink)" "true False"
    type "open sesame" -k Return; sleep 1.5
    check "and it is there afterwards" "$(hyprctl -j locked | jq .locked) $(pink) $(holding)" "false True 1"
    # The lock comes while the seconds are counted, and the window comes back under it.
    echo '{"screenshotDelay": 3}' > "$settings"; sleep 1
    again; sleep 0.7; mgem-lock wait; wait_for 1 opened; sleep 1
    check "under the lock none is taken" "$(hyprctl -j locked | jq .locked) $(holding) $(pink)" "true 0 False"
    type "open sesame" -k Return; sleep 1.5
    check "what is typed there does not reach the window" "$(hyprctl -j locked | jq .locked) $(opened) $(holding) $(count)" "false 1 0 0" ;;
keys)
    one
    type -M logo -M shift -k p -m shift -m logo; wait_for 1 opened; sleep 1
    check "Super+Shift+P opens the window" "$(opened) $(capture)" "1 0"
    type -k Escape; wait_for 0 opened; sleep 0.5
    begin
    type -k Print; choosing
    check "Print lets one choose while the window asks" "$(layer mgem-capture) $(opened)" "1 1"
    drag 100 100 400 350; wait_for 1 count; sleep 0.7
    check "it saves, copies and tells at once" "$(count) $(size_of "$(ls "$folder"/*.png)") $(offers image/png) $(
        told | cut -d' ' -f1-4) $(opened) $(holding)" "1 300 x 250 1 Picture saved and copied 1 0"
    sleep 7
    press 402 103; type -k Return; wait_for 0 opened; wait_for 1 opened; sleep 1.2
    type -M logo -k Print -m logo; wait_for 2 count; sleep 0.7
    check "so do the others while it shows a picture, which stays" "$(count) $(opened) $(holding) $(notices)" "2 1 1 2"
    cancel; wait_for 0 opened; sleep 7
    begin; type -k Return; choosing; sleep 2
    type -k Print; wait_for 0 layer mgem-capture; wait_for 1 opened; sleep 0.5
    check "Print while the window lets one choose ends that, and it is back" "$(layer mgem-capture) $(opened) $(count) $(holding)" "0 1 2 0"
    echo '{"screenshotDelay": 5}' > "$settings"; sleep 1
    type -k Return; wait_for 1 layer mgem-countdown; sleep 2.3
    type -k Print; wait_for 0 layer mgem-countdown; wait_for 1 opened; sleep 0.5
    check "so it does while the seconds are counted" "$(layer mgem-countdown) $(opened) $(count)" "0 1 2"
    echo '{}' > "$settings"; sleep 1
    press 289 61; press 402 103; type -k Return; wait_for 1 capture; wait_for 0 capture; sleep 1.5
    check "a recording from the window has it away" "$(opened) $(grep -c . "$XDG_RUNTIME_DIR/mgem-recording.lock")" "0 0"
    type -M logo -k Print -m logo; wait_for 3 count
    check "a picture is taken meanwhile as ever" "$(count) $(opened)" "3 0"
    type -M logo -M shift -k Print -m shift -m logo; wait_for 1 opened; sleep 1
    check "the key for recordings ends it, and the window has it" "$(opened) $(count 'recording_*.gif') $(basename "$(held)" | cut -c1-10)" "1 0 recording_" ;;
edit)
    window secret "#30a0c0" 200 150 500 300 -o hide_window_decorations=yes
    begin; take_screen
    file="$(held)"; name="$(basename "$file")"
    check "what is to be covered is there" "$(colour "$file" 400 300)" 30a0c0
    edit; sleep 1.5
    check "Edit has the editor, and not the window" "$(opened) $(hyprctl -j activewindow | jq -r '.title, .floating' | paste -sd' ')" "1 $name true"
    # All of the picture is covered: the whole of it is chosen by the keys.
    cover() { type u; type -k Right; for _ in $(seq 40); do echo "-k Up"; done | xargs -n 80 bash -c 'type "$@"' sh; type -k Return; sleep 0.4; }
    cover
    type -k Escape; wait_for Screenshot front; sleep 1.5
    check "closed, the window is back, with nobody asked" "$(opened) $(front)" "1 Screenshot"
    check "the picture has the change, and is saved nowhere" "$(holding) $(basename "$(held)") $(count) $(offers image/png)" "1 $name 0 0"
    check "and nothing of what was under it" "$(colour "$file" 640 200)" 000000
    grim /tmp/shows.png
    IFS=, read -r x y w h < <(place Screenshot)
    check "which the window shows" "$(colour /tmp/shows.png $((x + 252)) $((y + 100)))" 000000
    edit; sleep 1.5; type -k Escape; sleep 1.5
    check "closed without a change it is as it was" "$(opened) $(count) $(colour "$file" 640 200)" "1 0 000000"
    edit; sleep 1.5
    type p; type -M ctrl s -m ctrl; sleep 0.5
    type c; type -k Right -k Return; sleep 0.4; type -M ctrl s -m ctrl; sleep 2
    check "Ctrl+S saves it, by the name of when it was taken" "$(ls "$folder") $(size_of "$folder/$name")" "$name 640 x 360"
    check "and copies it" "$(wl-paste --type image/png | cmp - "$folder/$name" && echo same)" same
    type -k Escape; sleep 1.5
    grim /tmp/saved.png
    check "the window has the saved one" "$(opened) $(front) $(count)" "1 Screenshot 1"
    press 243 355 1.5
    type c; type -k Right -k Return; sleep 0.4
    type -k Escape; sleep 0.9
    check "a change to a saved one asks, as ever" "$(opened)" 2
    type -k Return; wait_for 1 opened; sleep 1.5
    check "and is saved in its place" "$(count) $(size_of "$folder/$name")" "1 320 x 180"
    type -k Return; wait_for 0 opened
    gone "of the picture"
    begin; take_screen; copy; edit; sleep 1.5
    type c; type -k Right -k Return; sleep 0.4
    hyprctl eval 'hl.dispatch(hl.dsp.window.close())' > /dev/null; sleep 2.5
    check "a change is kept when the editor is closed from outside" "$(opened) $(front) $(size_of "$(held)")" "1 Screenshot 640 x 360"
    type -k Escape; sleep 0.9
    check "what was copied before the change does not count" "$(opened) $(holding)" "2 1"
    type -k Escape; sleep 0.4; cancel; wait_for 0 opened
    check "without complaints" "$(complaints /tmp/window.log)" "" ;;
last)
    one
    begin
    grim /tmp/none.png
    IFS=, read -r x y w h < <(place Screenshot)
    # The line around a button is grey when it cannot be pressed.
    edge_of_last() { colour "$1" $((x + 60)) $((y + 223)); }
    check "without any the button is dimmed" "$(edge_of_last /tmp/none.png)" 737373
    press 81 232
    check "and does nothing" "$(opened) $(place Screenshot | cut -d, -f4)" "1 266"
    type -k Escape; wait_for 0 opened
    mkdir -p "$folder" ~/elsewhere
    python3 -I - "$folder" <<'P'
import cairo, pathlib, sys
folder = pathlib.Path(sys.argv[1])
def picture(path, colour):
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, 300, 200)
    context = cairo.Context(surface); context.set_source_rgb(*colour); context.paint()
    surface.write_to_png(str(path))
for n in range(10000):
    (folder / f"screenshot_2025-01-01_{n // 3600:02d}-{n // 60 % 60:02d}-{n % 60:02d}.png").touch()
picture(folder / "screenshot_2026-02-02_10-00-00.png", (0, 0.4, 1))
picture(folder / "zoo.png", (1, 0, 1))
picture(folder.parent.parent / "elsewhere/secret.png", (1, 0, 1))
(folder / "screenshot_2027-01-01_10-00-00.png").symlink_to(folder.parent.parent / "elsewhere/secret.png")
P
    begin
    grim /tmp/some.png
    check "with one it can be pressed, also among ten thousand" "$(edge_of_last /tmp/some.png)" 000000
    began="$(date +%s%N)"; /usr/libexec/mgem-keep-picture last "$folder" > /dev/null
    took=$((($(date +%s%N) - began) / 1000000))
    check "which costs little" "$([ "$took" -lt 500 ] && echo so || echo "$took ms")" so
    press 81 232 1.5
    grim /tmp/last.png
    IFS=, read -r x y w h < <(place Screenshot)
    check "it shows the newest that was taken here, and no link to elsewhere" \
        "$h $(colour /tmp/last.png $((x + 252)) $((y + 140)))" "390 0066ff"
    check "which is saved" "$(holding)" 0
    press 50 355 1
    check "Back leads to the window that asks" "$(opened) $(place Screenshot | cut -d, -f4)" "1 266"
    press 81 232 1.5; type -M alt -k Left -m alt; sleep 1
    check "so does Alt+Left" "$(opened) $(place Screenshot | cut -d, -f4)" "1 266"
    press 81 232 1.5
    press 376 355 1
    check "it can be copied" "$(wl-paste --type image/png | cmp - "$folder/screenshot_2026-02-02_10-00-00.png" && echo same)" same
    press 309 355 1.5
    check "and changed" "$(hyprctl -j activewindow | jq -r .title)" screenshot_2026-02-02_10-00-00.png
    type c; type -k Right -k Return; sleep 0.4; type -M ctrl s -m ctrl; sleep 2; type -k Escape; sleep 1.5
    check "in its own place" "$(size_of "$folder/screenshot_2026-02-02_10-00-00.png") $(count 'screenshot_202[67]*')" "150 x 100 1"
    type -k Escape; wait_for 0 opened
    check "closed, it is not asked about, and stays" "$(opened) $(count 'screenshot_2026*')" "0 1"
    begin; press 289 61
    IFS=, read -r x y w h < <(place Screenshot)
    grim /tmp/film.png
    check "there is no recording yet" "$(colour /tmp/film.png $((x + 60)) $((y + 253)))" 737373
    type -k Escape; wait_for 0 opened
    mgem-screenshot record screen 2> /dev/null & sleep 3.5; mgem-screenshot record screen 2> /dev/null
    wait_for 1 count 'recording_*.gif'; sleep 1
    begin; press 289 61; press 89 262 2
    check "the last recording is shown too" "$(place Screenshot | cut -d, -f4) $(holding) $(find "$XDG_RUNTIME_DIR" -name played.gif | wc -l)" "390 0 1"
    type -k Escape; wait_for 0 opened
    gone ;;
full)
    one
    # A memory of its own that is small, in which programs find all else that is there.
    in_small() { # in_small COMMAND, with $small as that memory
        unshare --user --map-current-user --keep-caps --mount bash -c '
            mkdir -p /tmp/small && mount -t tmpfs -o size=6m,mode=0700 none /tmp/small && ln -s "$XDG_RUNTIME_DIR"/* /tmp/small/
            export XDG_RUNTIME_DIR=/tmp/small; '"$1"
    }
    # The rest of the memory fills up while the window is there. The picture of this screen takes 3.7 MB of pixels.
    in_small 'head -c 4500k /dev/zero > /tmp/small/full
        mgem-screenshot 2> /tmp/small.log & script=$!
        for _ in $(seq 100); do [ -e /tmp/go ] && break; sleep 0.1; done; rm -f /tmp/small/full
        for _ in $(seq 100); do [ -e /tmp/look ] && break; sleep 0.1; done
        ls /tmp/small/mgem-screenshot.*/taken > /tmp/there; wait $script; ls -d /tmp/small/mgem-screenshot.?????? > /tmp/after 2>&1' &
    wait_for 1 opened; sleep 1.5
    press 402 103; type -k Return; wait_for 0 opened; wait_for 1 opened; sleep 1
    check "with no room in memory the window is back" "$(opened) $(place Screenshot | cut -d, -f4)" "1 296"
    check "and says why" "$(says_why)" True
    touch /tmp/go; sleep 0.5
    type -k Return; wait_for 0 opened; wait_for 1 opened; sleep 1.5
    touch /tmp/look; sleep 0.5
    check "and with room again there is a picture" "$(place Screenshot | cut -d, -f4) $(wc -l < /tmp/there)" "390 1"
    cancel; wait_for 0 opened; sleep 0.5
    check "of which nothing is left" "$(grep -c 'No such file' /tmp/after)" 1
    # A disk of its own for the pictures.
    mkdir -p "$folder"
    unshare --user --map-current-user --keep-caps --mount bash -c '
        mount -t tmpfs -o size=8k none "$1"; mgem-screenshot 2> /dev/null; ls "$1" | wc -l > /tmp/saved' sh "$folder" &
    wait_for 1 opened; sleep 1.5
    take_screen; save
    check "a full disk is told, and the picture is kept" "$(opened) $(holding) $(place Screenshot | cut -d, -f4)" "1 1 390"
    check "with the reason in the window" "$(says_why)" True
    copy
    check "it can be copied then" "$(wl-paste --type image/png | cmp - "$(held)" && echo same)" same
    type -k Escape; wait_for 0 opened; sleep 0.3
    check "and nothing of it is on the disk" "$(cat /tmp/saved)" 0
    begin; take_screen
    chmod 500 "$folder"; save
    check "so is a closed folder" "$(opened) $(holding) $(count)" "1 1 0"
    type -k Escape; sleep 0.9; type -k Return; sleep 1.5
    check "also when the window was to close with that" "$(opened) $(holding)" "1 1"
    rmdir "$folder"; save
    check "one that is gone is made again" "$(count) $(stat -c %a "$folder")" "1 700"
    type -k Return; wait_for 0 opened
    gone "in the end" ;;

clipboard)
    one
    begin; take_screen; save; type -k Return; wait_for 0 opened
    mkdir /tmp/none; printf '#!/bin/sh\nexit 1\n' > /tmp/none/wl-copy; chmod +x /tmp/none/wl-copy
    PATH="/tmp/none:$PATH" mgem-screenshot 2> /dev/null & wait_for 1 opened; sleep 1
    take_screen; copy
    check "a clipboard that fails is told" "$(says_why)" True
    type -k Escape; sleep 0.9
    check "and the picture is asked about" "$(opened) $(holding)" "2 1"
    type -k Escape; sleep 0.4; cancel; wait_for 0 opened
    gone
    # The last picture. What the editor saves of it cannot be copied, which takes a while to be known.
    printf '#!/bin/sh\nsleep 1\nexit 1\n' > /tmp/none/wl-copy
    PATH="/tmp/none:$PATH" mgem-screenshot "$(ls "$folder"/*.png)" 2> /dev/null & wait_for 1 opened; sleep 1.5
    outside() { hyprctl eval 'hl.dispatch(hl.dsp.window.close())' > /dev/null; }
    change() { type c; type -k Right -k Return; sleep 0.4; }
    change; type -M ctrl s -m ctrl; outside; sleep 3
    check "closed while it saves, the editor stays to say what went wrong" "$(opened) $(size_of "$(ls "$folder"/*.png)")" "1 640 x 360"
    type -k Escape; wait_for 0 opened
    PATH="/tmp/none:$PATH" mgem-screenshot "$(ls "$folder"/*.png)" 2> /dev/null & wait_for 1 opened; sleep 1.5
    chmod 500 "$folder"
    change; type -M ctrl s -m ctrl; outside; sleep 3
    check "so it does when nothing could be saved" "$(opened) $(size_of "$(ls "$folder"/*.png)")" "1 640 x 360"
    chmod 700 "$folder"
    type -k Escape; sleep 0.9
    check "with the change" "$(opened)" 2
    type -k Return; sleep 3
    check "which can be saved then" "$(size_of "$(ls "$folder"/*.png)")" "320 x 180"
    type -k Escape; wait_for 0 opened
    # One that does not answer, which is given up after five seconds.
    printf '#!/bin/sh\nexec sleep 100\n' > /tmp/none/wl-copy
    PATH="/tmp/none:$PATH" mgem-screenshot 2> /dev/null & wait_for 1 opened; sleep 1
    take_screen; kept="$(held)"; press 387 355
    point 88 14; click; sleep 0.4; type t -k Return; sleep 0.5
    check "while it copies, Take again in the menu does nothing" "$([ -f "$kept" ] && echo there) $(opened)" "there 1"
    type -k Escape; sleep 5
    press 387 355; outside; sleep 1
    check "closed meanwhile the window goes" "$(opened) $(holding)" "0 1"
    wait_for 1 opened; sleep 1
    check "and is back when that fails, and says why" "$(opened) $(says_why) $([ -f "$kept" ] && echo there)" "1 True there"
    cancel; wait_for 0 opened
    gone "in the end" ;;
record)
    one
    begin; press 289 61; press 402 103; type -k Return; wait_for 1 capture; wait_for 0 capture; sleep 2.5
    mgem-screenshot record part; wait_for 1 opened; sleep 1.5
    file="$(held)"; name="$(basename "$file")"
    check "a recording comes back too, and is nowhere else" "$(holding) ${name%%_*} $(stat -c %a "$file") $(count '*') $(
        offers text/uri-list) $(notices)" "1 recording 600 0 0 0"
    grim /tmp/film.png
    cp "$file" /tmp/film.gif
    copy
    check "copying saves it, as a file is what is pasted" "$(cmp "$folder/$name" /tmp/film.gif && echo same) $(
        wl-paste --no-newline --type text/uri-list | tr -d '\r\n')" "same file://$folder/$name"
    press 454 355
    gone "of it"
    begin; press 289 61; type -k Return; choosing; drag 100 100 500 400; sleep 2.5
    type -M logo -M shift -k Print -m shift -m logo; wait_for 1 opened; sleep 1.5
    check "a part of the screen" "$(size_of "$(held)") $(holding)" "400 x 300 1"
    type -k Escape; sleep 0.9
    check "it is asked about as well" "$(opened)" 2
    type -k Return; wait_for 0 opened
    check "and saved" "$(count '*.gif')" 2
    begin; press 289 61; press 402 103; type -k Return; wait_for 1 capture; wait_for 0 capture; sleep 2.5
    mgem-lock wait; wait_for 1 opened; sleep 1
    check "the lock ends one, and is over the window" "$(hyprctl -j locked | jq .locked) $(holding)" "true 1"
    type "open sesame" -k Return; sleep 1.5
    grim /tmp/locked.png
    check "which has it afterwards" "$(opened) $(count '*.gif') $(holding)" "1 2 1"
    cancel; wait_for 0 opened
    check "Cancel leaves nothing of it" "$(count '*.gif')" 2
    gone
    # Refused, the window is back sooner than it can be seen to have gone.
    under_way() { flock -n "$XDG_RUNTIME_DIR/mgem-recording.lock" true && echo no || echo yes; }
    mgem-screenshot record screen 2> /dev/null & wait_for 1 capture; wait_for 0 capture; sleep 1.5
    begin; press 289 61; press 402 103; type -k Return; sleep 2.5
    check "while one is made there is no other, and the window says so" "$(says_why) $(holding) $(under_way)" "True 0 yes"
    mgem-screenshot record screen; wait_for 3 count '*.gif'
    check "the one goes on until it is ended" "$(count '*.gif') $(under_way)" "3 no"
    mgem-screenshot screen --delay 9 2> /dev/null & wait_for 1 layer mgem-countdown
    press 189 61; press 184 103; type -k Return; sleep 2.5
    check "nor a picture while seconds are counted for another" "$(says_why) $(holding) $(layer mgem-countdown)" "True 0 1"
    wait_for 1 count
    check "which is taken" "$(count)" 1
    cancel; type -k Escape; wait_for 0 opened
    check "without complaints" "$(complaints /tmp/window.log)" "" ;;
menus)
    mkdir -p "$folder"
    python3 -I - "$folder" <<'P'
import cairo, sys
surface = cairo.ImageSurface(cairo.FORMAT_RGB24, 300, 200)
context = cairo.Context(surface); context.set_source_rgb(0, 0.4, 1); context.paint()
surface.write_to_png(sys.argv[1] + "/a.png")
P
    # One picture of one point.
    printf 'GIF89a\1\0\1\0\200\0\0\0\0\0\377\377\377!\371\4\0\144\0\0\0,\0\0\0\0\1\0\1\0\0\2\2D\1\0;' > "$folder/b.gif"
    echo words > "$folder/c.txt"
    # By its first letter, in a menu that is open. Dimmed, it is not chosen by that.
    choose() { type e -k Return; sleep 1.5; }
    mgem-files "$folder" 2> /dev/null & wait_for 1 windows mgem-files; sleep 1.5
    IFS=, read -r x y w h < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-files") | (.at + .size) | join(",")')
    icon() { point $((x + 60 + $1 * 110)) $((y + 100)); click; sleep 0.3; click right; sleep 0.7; }
    icon 0; grim /tmp/menu.png; choose
    check "Edit picture in a file window opens the editor" "$(opened) $(front)" "1 a.png"
    type -k Escape; wait_for 0 opened
    icon 2; grim /tmp/words.png; type -k Escape; sleep 0.3
    icon 1; grim /tmp/film.png; choose
    check "not for a GIF" "$(opened)" 0
    hyprctl eval 'hl.dispatch(hl.dsp.window.close({ window = "class:^mgem-files$" }))' > /dev/null; sleep 0.7
    mgem-pictures "$folder/a.png" 2> /dev/null & wait_for 1 windows mgem-pictures; sleep 2
    IFS=, read -r x y w h < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-pictures") | (.at + .size) | join(",")')
    point $((x + w / 2)) $((y + h / 2)); click right; sleep 0.7; choose
    check "in the window for pictures it does so too" "$(opened) $(front)" "1 a.png"
    type c; type -k Right -k Return; sleep 0.4; type -M ctrl s -m ctrl; sleep 2; type -k Escape; wait_for 0 opened
    check "and saves in its place" "$(size_of "$folder/a.png")" "150 x 100"
    mgem-screenshot "$folder/b.gif" 2> /dev/null & wait_for 1 opened; sleep 2
    type u; type -k Right -k Return -M ctrl s -m ctrl; sleep 1
    check "the editor says itself that it takes no GIF" "$(ls "$folder" | paste -sd' ')" "a.png b.gif c.txt" ;;
*)
    sed -n '4,/^set/s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
exit "$failed"
