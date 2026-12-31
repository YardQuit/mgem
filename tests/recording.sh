#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks recordings of the screen in a real MGEM session, as screen_tools.sh says. The parts do not depend on each
# other:
#   recording.sh part      a part of the screen, the same key again, the file, the clipboard, the notice and playing it
#   recording.sh bar       the button in the menu bar, the pointer, the whole screen and pictures meanwhile
#   recording.sh secret    the lock, a question for a password, and windows that are not to be seen
#   recording.sh window    a window that moves, changes its size, is on another workspace or is closed
#   recording.sh animated  a window that comes and goes by and by
#   recording.sh unseen    mgem-shell is started again or hangs
#   recording.sh alone     the recorder is killed, and mgem-shell is gone
#   recording.sh folders   a full disk and a closed folder
#   recording.sh memory    no room for the pixels
#   recording.sh screens   a screen with another scale, and one that gets another
#   recording.sh turned    a screen that is turned, and unplugged
#   recording.sh twice     two starts at once, a choice that is left, and keys
#   recording.sh start     the small window that asks what is wanted
#   recording.sh longest   a whole minute of a screen that changes all over, and the memory for that
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
. "$(dirname "${BASH_SOURCE[0]}")/screen_tools.sh"
folder=~/Pictures/Screenshots
frames=/mgem/tests/gif_frames.py
count() { find "$folder" -maxdepth 1 -name 'recording_*.gif' 2> /dev/null | wc -l; }
newest() { find "$folder" -maxdepth 1 -name '*.gif' -printf '%T@ %p\n' | sort -n | tail -1 | cut -d' ' -f2-; }
seen() { "$frames" "$(newest)" "$@"; }
# The numbers of the processes that record.
recorders() {
    local process
    for process in /proc/[0-9]*; do
        { tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null |
            grep -q '^/usr/libexec/mgem-keep-picture --tell 7 record' &&
            [ "$(readlink "$process/fd/7")" = "$XDG_RUNTIME_DIR/mgem-recording.lock" ] && echo "${process#/proc/}"
    done
}
recording() { recorders | wc -l; }
# Whether the menu bar shows that something is recorded, by the red of its sign.
first="$(hyprctl -j monitors | jq -r '.[0].name')"
sign() {
    grim -o "$first" /tmp/bar.png
    python3 -I -c 'import cairo
bar = bytes(cairo.ImageSurface.create_from_png("/tmp/bar.png").get_data())[:1280 * 4 * 26]
print("shown" if bar.count(b"\x20\x20\xd0\xff") > 30 else "none")'
}
# Whether two pictures of the screen look alike below the menu bar and a notice, which goes when the lock comes. A
# recording has not all colours of a shadow.
unlike() {
    python3 -I -c 'import cairo, sys
one, other = (bytes(cairo.ImageSurface.create_from_png(path).get_data())[1280 * 4 * 150::29] for path in sys.argv[1:])
print("other" if sum(abs(a - b) > 40 for a, b in zip(one, other)) > 50 else "alike")' "$@"
}
# The beginning of the notice of the newest recording, which comes after its file.
why() {
    for _ in $(seq 50); do told | grep -q "$(basename "$(newest)")" && break; sleep 0.1; done
    told | cut -d. -f1
}
begin() { mgem-screenshot record "$@" 2>> /tmp/recording.log & script=$!; }
# Begins with the part from 100, 100 to 500, 400.
begin_part() { begin part; choosing; drag 100 100 500 400; wait_for shown sign; }
# Ends it as the person does. When nothing is recorded that would let one choose a part, and wait.
end() {
    if [ "$(recording)" = 0 ]; then
        echo "FAIL there is no recording to end: $(told)"; failed=1
        return
    fi
    mgem-screenshot record part; wait_for 0 recording; sleep 0.3
}
# Gives the window "one", which is made by "changing", another colour.
changing() {
    kitty --title one -o background=#204060 -o cursor=none -o hide_window_decorations=yes sh -c '
        while read -r colour < /tmp/colours; do printf "\033]11;%s\007\033[?25l" "$colour"; done' 2> /dev/null &
    one=$!
    wait_for one title; sleep 0.3
    hyprctl eval "local w = 'title:^one\$'; hl.dispatch(hl.dsp.window.resize({ window = w, x = 500, y = 300 }))
        hl.dispatch(hl.dsp.window.move({ window = w, x = 200, y = 150 }))" > /dev/null
    sleep 0.5
}
mkfifo /tmp/colours; exec 5<> /tmp/colours
colour_of_one() { echo "$1" >&5; sleep "${2:-0.5}"; }
title() { hyprctl -j activewindow | jq -r .title; }
move_one() { # move_one "x = X, y = Y" [SECONDS]
    hyprctl eval "hl.dispatch(hl.dsp.window.move({ window = 'title:^one\$', $1 }))" > /dev/null; sleep "${2:-0.5}"
}
# Gives the second screen a scale, a size and a turn. It is made when it is not there.
second() {
    hyprctl -j monitors | grep -q '"name": "SECOND"' || hyprctl output create headless SECOND > /dev/null
    hyprctl eval "hl.monitor({ output = 'SECOND', mode = '${2:-1600x900}@60', position = '1280x0', scale = $1,
        transform = ${3:-0} })" > /dev/null; sleep 1.5
}
there() { hyprctl eval 'hl.dispatch(hl.dsp.focus({ monitor = "SECOND" }))' > /dev/null; sleep 0.5; }
begin_there() { there; begin "$1"; wait_for shown sign; sleep 0.7; }
gone() { # nothing of a recording is left but its file
    check "nothing is left${1:+ $1}" "$(recording) $(capture) $(sign) $(ls -A "$XDG_RUNTIME_DIR" |
        grep -c -E '^(mgem-capture|mgem-recording\.stop|mgem-screen-.*|\.?mgem-screenshot\..*)$') $(ls -A "$folder" |
        grep -c -v '^recording_.*\.gif$')" "0 0 none 0 0"
}

case "${1:-}" in
part)
    changing; point 1270 710
    check "nothing is shown before" "$(sign)" none
    begin_part
    check "the bar shows it" "$(sign) $(recording)" "shown 1"
    grim -g "100,100 400x300" /tmp/part.png
    sleep 0.5; colour_of_one "#c04020"; colour_of_one "#20c040"
    end
    check "the same key again saves it" "$(count) $(sign)" "1 none"
    check "with each colour as it was" "$(seen at 200 200)" "204060 c04020 20c040"
    seen save 0 /tmp/first.png
    check "and what is around it" "$(colour /tmp/first.png 50 20)" "$(colour /tmp/part.png 50 20)"
    read -r size pictures length <<< "$(seen facts)"
    check "it has the size of the part" "$size" 400x300
    check "pictures that are alike are one" "$([ "$pictures" -le 8 ] && echo few || echo "$pictures")" few
    check "and it lasts as long as it took" "$([ "$length" -ge 150 ] && [ "$length" -le 600 ] && echo so || echo "$length")" so
    check "only the person can read it" "$(stat -c %a "$(newest)") $(stat -c %a "$folder")" "600 700"
    check "it has a name with the time" "$(basename "$(newest)" | sed 's/[0-9]/0/g')" "recording_0000-00-00_00-00-00.gif"
    check "it is copied as a file" "$(wl-paste --no-newline --type text/uri-list | tr -d '\r\n')" "file://$(newest)"
    check "a notice says so" "$(told)" "Recording saved and copied $(basename "$(newest)") is in $folder."
    gone "then"
    # The helper waits for a click on its notice for ten minutes, and has let go of the pixels.
    waiting="$(cat "$XDG_RUNTIME_DIR/mgem-keep-picture.waits")"
    check "nor of the pixels" "$(grep -c mgem-keep-picture "/proc/$waiting/maps" | sed 's/^[1-9].*/waits/') $(
        grep -c mgem-screen "/proc/$waiting/maps")" "waits 0"
    point 1120 60; click; wait_for 1 windows mgem-screenshot; sleep 1.2
    check "a click on it plays it" "$(hyprctl -j activewindow | jq -r .title)" "$(basename "$(newest)")"
    for n in 1 2 3 4 5 6; do grim -t ppm - | md5sum; sleep 0.35; done > /tmp/sums
    check "and it moves" "$([ "$(sort -u /tmp/sums | wc -l)" -ge 3 ] && echo moves)" moves
    type -k Escape; wait_for 0 windows mgem-screenshot
    check "Escape closes that" "$(windows mgem-screenshot)" 0
    begin_part; sleep 2; end
    check "a still screen is one picture" "$(seen facts | cut -d' ' -f1,2)" "400x300 1"
    check "without complaints" "$(complaints /tmp/recording.log)" "" ;;
bar)
    changing; point 640 300
    begin screen; wait_for shown sign; sleep 0.5
    mgem-screenshot screen > /dev/null 2>&1 & sleep 2
    check "a picture can be taken meanwhile" "$(find "$folder" -name '*.png' | wc -l) $(recording)" "1 1"
    find "$folder" -name '*.png' -delete
    colour_of_one "#c04020"
    grim /tmp/all.png
    # The sign is the first at the right; the bell is beside it.
    x="$(python3 -I -c 'import cairo
picture = cairo.ImageSurface.create_from_png("/tmp/all.png")
print(bytes(picture.get_data()).find(b"\x20\x20\xd0\xff") % picture.get_stride() // 4)')"
    point "$x" 13; click; wait_for 0 recording; sleep 0.3
    check "its button ends it" "$(count) $(sign)" "1 none"
    check "the whole screen" "$(seen facts | cut -d' ' -f1)" 1280x720
    check "with the sign in it" "$([ "$(seen has d02020)" -gt 0 ] && echo there)" there
    check "and the pointer" "$("$frames" "$(newest)" save 0 /tmp/first.png; colour /tmp/first.png 640 300 | grep -v 204060 | wc -l)" 1
    gone
    echo '{"recordPointer": false}' > "$settings"; sleep 1; colour_of_one "#204060"; point 640 300
    begin screen; wait_for shown sign; sleep 0.6; end
    check "or without it" "$("$frames" "$(newest)" save 0 /tmp/first.png; colour /tmp/first.png 640 300)" 204060
    begin screen; wait_for shown sign; sleep 0.5
    # Another program that says it records, all the time.
    python3 -I -c 'import os, socket, time
bar = socket.socket(socket.AF_UNIX); bar.connect(os.environ["XDG_RUNTIME_DIR"] + "/mgem-recording-" + os.environ["WAYLAND_DISPLAY"])
bar.setblocking(False); heard = b""
for _ in range(20):
    bar.send(b"saving 7\n"); time.sleep(0.1)
    try: heard += bar.recv(100)
    except BlockingIOError: pass
print("heard", heard.decode().split())' > /tmp/heard & sleep 1; grim -o "$first" /tmp/during.png; wait $!
    n="$(count)"; point "$x" 13; click; wait_for 0 recording; sleep 0.3
    check "another program does not get the sign" "$(cat /tmp/heard)" "heard []"
    check "and the button is for the one that records" "$(($(count) - n))" 1
    echo '{"keys": {"record_screen": ["SUPER + CTRL + Print"]}}' > ~/.config/mgem/shortcuts.json; sleep 2
    begin screen; wait_for shown sign; sleep 0.5; n="$(count)"
    hyprctl eval 'hl.dispatch(hl.dsp.window.fullscreen({ window = "title:^one$" }))' > /dev/null; sleep 0.7
    check "a window that fills the screen covers it" "$(sign) $(recording)" "none 1"
    type -M logo -M ctrl -k Print -m ctrl -m logo; wait_for 0 recording; sleep 0.3
    check "and its key ends it there" "$(($(count) - n))" 1 ;;
secret)
    changing; point 1270 710
    begin_part
    question; sleep 1
    check "while a password is asked for the recorder waits" "$(recording)" 1
    colour_of_one "#c04020"
    kill "$question"; wait_for 0 layer mgem-password; wait_for shown sign; sleep 0.7
    colour_of_one "#20c040"
    end
    check "nothing of the question, nor of what was behind it" "$(seen has ff00ff) $(count)" "0 1"
    seen at 200 200 > /tmp/found
    check "and it goes on afterwards" "$(cat /tmp/found)" "204060 c04020 20c040"
    rm "$(newest)"
    # What it is compared with has no pointer.
    echo '{"recordPointer": false}' > "$settings"
    colour_of_one "#204060" 1
    begin screen; wait_for shown sign; sleep 0.7
    grim /tmp/before.png
    mgem-lock wait; sleep 1.2
    grim /tmp/locked.png
    check "the lock ends it" "$(hyprctl -j locked | jq .locked) $(recording) $(count)" "true 0 1"
    begin screen; sleep 1.5
    check "under the lock none begins" "$(recording) $(count)" "0 1"
    type "open sesame" -k Return; sleep 1.5
    check "it opens" "$(hyprctl -j locked | jq .locked)" false
    check "the notice says why it ended" "$(why)" "Recording saved and copied The screen was locked"
    seen save -1 /tmp/last.png
    check "nothing of the lock is in it" \
        "$(unlike /tmp/last.png /tmp/before.png) $(unlike /tmp/locked.png /tmp/before.png)" "alike other"
    rm "$(newest)"
    begin screen; wait_for shown sign; sleep 0.5
    question mgem-dim; wait_for 0 recording; sleep 0.3
    check "it ends when the screens go off" "$(count) $(seen has ff00ff)" "1 0"
    kill "$question"; wait_for 0 layer mgem-dim; rm "$(newest)"
    window hidden "#ff00ff" 720 150 300 300
    hyprctl eval 'hl.window_rule({ match = { title = "^hidden$" }, no_screen_share = true })' > /dev/null; sleep 0.7
    window pinentry "#fe00fe" 720 460 300 200 --class pinentry-qt
    begin screen; wait_for shown sign; sleep 0.5
    move_one "x = 210, y = 160"; colour_of_one "#c04020"
    end
    # Hyprland leaves some points at the very corners, in the pictures of all programs.
    check "windows that ask not to be seen are in no picture" "$(seen at 800 300) $(seen at 730 160) $(seen at 800 560)" \
        "000000 000000 000000"
    gone ;;
window)
    window under "#ff00ff" 100 100 1000 600
    changing; point 1270 710
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "title:^one$" }))' > /dev/null; sleep 0.3
    begin window; wait_for shown sign; sleep 0.6
    move_one "x = 600, y = 300" 0.8; colour_of_one "#c04020"
    end
    check "it is followed when it moves" "$(seen at 250 200) $(seen facts | cut -d' ' -f1)" "204060 c04020 502x347"
    check "and its line stays at the edge" "$(seen at 0 200 | wc -w)" 1
    colour_of_one "#204060"
    begin window; wait_for shown sign; sleep 0.6
    hyprctl eval 'hl.dispatch(hl.dsp.window.resize({ window = "title:^one$", x = 300, y = 200 }))' > /dev/null; sleep 0.8
    end
    check "made smaller, what is under it does not come in" "$(seen has ff00ff) $(seen at 450 250)" "0 204060 000000"
    hyprctl eval 'hl.dispatch(hl.dsp.window.resize({ window = "title:^one$", x = 500, y = 300 }))' > /dev/null; sleep 0.5
    begin window; wait_for shown sign; sleep 0.6
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ workspace = 5 }))' > /dev/null; sleep 1.5
    check "on another workspace it waits" "$(recording) $(sign)" "1 shown"
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ workspace = 1 }))' > /dev/null; sleep 0.7
    colour_of_one "#c04020"
    end
    check "and goes on when it is back" "$(seen at 250 200) $(seen has ff00ff)" "204060 c04020 0"
    n="$(count)"
    begin window; wait_for shown sign; sleep 0.6
    kill "$one"; wait_for 0 recording; sleep 0.3
    check "it ends with the window" "$(count) $(why)" "$((n + 1)) Recording saved and copied The window was closed"
    check "and has nothing of what was behind it" "$(seen has ff00ff)" 0
    gone ;;
animated)
    hyprctl eval 'hl.config({ animations = { enabled = true } })' > /dev/null
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ workspace = 5 }))' > /dev/null; sleep 1
    window other "#ff00ff" 0 26 1280 690; sleep 0.5
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ workspace = 1 }))' > /dev/null; sleep 1
    window under "#ff00ff" 100 100 1100 600
    changing; point 1270 710; sleep 1
    check "windows move by and by" "$(hyprctl repl 'return mgem.pictures.seen()' |
        grep -o '"animated": [a-z]*')" '"animated": true'
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "title:^one$" }))' > /dev/null; sleep 0.5
    begin window; wait_for shown sign; sleep 0.6
    for _ in 1 2 3 4; do
        hyprctl eval 'hl.dispatch(hl.dsp.focus({ workspace = 5 }))' > /dev/null; sleep 0.9
        hyprctl eval 'hl.dispatch(hl.dsp.focus({ workspace = 1 }))' > /dev/null; sleep 1.4
    done
    for place in "x = 600, y = 300" "x = 300, y = 120" "x = 650, y = 330" "x = 200, y = 150"; do move_one "$place" 1.4; done
    colour_of_one "#c04020" 1
    end
    check "nothing beside it is shown on its way" "$(seen has ff00ff)" 0
    check "and it is recorded where it stands" "$(seen at 250 200)" "204060 c04020"
    gone ;;
memory)
    changing; point 1270 710
    # Programs find all but room there. A picture of this screen takes 3.7 MB.
    mkdir /tmp/small
    unshare --user --map-current-user --keep-caps --mount sh -c '
        mount -t tmpfs -o size=2m none /tmp/small && ln -s "$XDG_RUNTIME_DIR"/* /tmp/small/ &&
            XDG_RUNTIME_DIR=/tmp/small "$@"' sh mgem-screenshot record screen 2> /tmp/said
    sleep 0.5
    check "Hyprland is there still" "$(hyprctl -j locked | jq .locked)" false
    check "it is told what is full" "$(grep -c '^there is no room left in /tmp/small, which is in memory$' /tmp/said)" 1
    check "in a notice too" "$(told | grep -c "^No recording there is no room left in /tmp/small")" 1
    # Not a byte is left.
    for what in "record part" part play; do
        [ "$what" != play ] || what="play $folder/none.gif"
        touch "$folder/none.gif"
        unshare --user --map-current-user --keep-caps --mount sh -c '
            mount -t tmpfs -o size=2m none /tmp/small && ln -s "$XDG_RUNTIME_DIR"/* /tmp/small/
            head -c 3m /dev/zero > /tmp/small/full
            XDG_RUNTIME_DIR=/tmp/small timeout 5 mgem-screenshot $1' sh "$what" 2>&1 |
            grep -c "^There is no room left in /tmp/small, which is in memory.$"
        sleep 2; told | cut -d' ' -f1-6 >> /tmp/notices
    done > /tmp/said
    check "not a word is lost where nothing fits" "$(tr '\n' ' ' < /tmp/said)" "1 1 1 "
    check "in notices too" "$(sort /tmp/notices | uniq -c | tr -s ' \n' ' ')" \
        " 1 No picture There is no room 2 No recording There is no room "
    rm -f "$folder/none.gif"
    gone ;;
unseen)
    changing; point 1270 710
    begin_part; sleep 0.5
    kill -KILL "$(processes apps/shell.qml)"; sleep 0.3
    colour_of_one "#ff00ff" 0.4
    colour_of_one "#c04020" 0.1
    wait_for shown sign; sleep 1
    check "the bar shows it again after a crash" "$(sign) $(recording)" "shown 1"
    colour_of_one "#20c040"
    end
    check "and nothing was recorded without it" "$(seen has ff00ff) $(seen at 200 200)" "0 204060 c04020 20c040"
    begin_part; sleep 0.5
    shell="$(processes apps/shell.qml)"
    kill -STOP "$shell"; sleep 3.5
    colour_of_one "#ff00ff" 1
    colour_of_one "#204060"
    kill -CONT "$shell"; sleep 1.5
    end
    check "nor while it hangs" "$(seen has ff00ff)" 0
    gone ;;
alone)
    changing; point 1270 710
    export "$(tr '\0' '\n' < "/proc/$(processes apps/shell.qml)/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=')"
    begin_part; sleep 0.5
    kill -KILL "$(recorders)"; sleep 0.7
    check "a recorder that is killed leaves nothing" "$(count) $(sign)" "0 none"
    gone "of it"
    begin_part; sleep 0.5; end
    check "and the next one is as ever" "$(count)" 1
    begin_part; sleep 0.5
    # Told to end, mgem-shell does not come back.
    kill "$(processes apps/shell.qml)"; sleep 5
    check "it waits for the bar" "$(recording)" 1
    sleep 7
    check "but not for ever" "$(recording) $(count)" "0 2"
    begin screen; sleep 12
    check "without a bar there is none" "$(recording) $(count) $(tail -1 /tmp/recording.log | grep -c 'no notice')" "0 2 1" ;;
folders)
    changing; point 1270 710
    mkdir -p "$folder"
    # A disk of its own, which is small.
    unshare --user --map-current-user --keep-caps --mount sh -c 'mount -t tmpfs -o size=60k none "$1" && shift && "$@"; ls -A "$HOME/Pictures/Screenshots" | wc -l > /tmp/left' \
        sh "$folder" mgem-screenshot record screen 2> /tmp/said &
    wait_for shown sign
    for n in $(seq 30); do move_one "x = $((200 + n * 9)), y = $((100 + n * 5))" 0.15; done; wait_for 0 recording; sleep 0.5
    check "a full disk is told" "$(grep -o 'there is no room left on the disk' /tmp/said)" "there is no room left on the disk"
    check "in a notice too" "$(told | grep -c "^No recording there is no room left on the disk")" 1
    check "and nothing is left there" "$(cat /tmp/left)" 0
    rmdir "$folder"; mkdir -m 500 "$folder"
    mgem-screenshot record screen 2> /tmp/said
    check "a closed folder is told before anything is recorded" "$(grep -c 'cannot be written to' /tmp/said)" 1
    chmod 700 "$folder"
    gone
    begin_part; sleep 0.5
    chmod 500 "$folder"; end
    check "one that is closed meanwhile is told too" "$(told | grep -c 'cannot be written to') $(count)" "1 0"
    chmod 700 "$folder"
    mkdir /tmp/none; printf '#!/bin/sh\nexit 1\n' > /tmp/none/wl-copy; chmod +x /tmp/none/wl-copy
    PATH="/tmp/none:$PATH" begin screen; wait_for shown sign; sleep 0.5; end
    check "without a clipboard it is saved" "$(count) $(why | cut -c1-20)" "1 Recording saved reco" ;;
screens)
    second 1.25
    # A window belongs to the screen on which it was opened, wherever it is moved like this.
    there; changing; move_one "x = 1400, y = 200"
    begin_there screen; colour_of_one "#c04020"
    end
    check "a screen at its own scale" "$(seen facts | cut -d' ' -f1) $(seen at 400 437)" "1600x900 204060 c04020"
    there; hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "title:^one$" }))' > /dev/null; sleep 0.3
    begin window; wait_for shown sign; sleep 0.7; move_one "x = 1401, y = 203"; colour_of_one "#204060"; end
    check "a window there, moved between two pixels" "$(seen facts | cut -d' ' -f1) $(seen at 300 200)" "627x433 c04020 204060"
    begin_there screen; second 1; colour_of_one "#c04020"
    check "it goes on at another scale" "$(recording)" 1
    end
    check "with what is on it then" "$(seen at 200 400)" "204060 c04020"
    gone ;;
turned)
    second 1; there; changing; move_one "x = 1400, y = 200"
    begin_there screen
    second 1 1600x900 1; wait_for 0 recording; sleep 0.3
    check "it ends when the screen is turned" "$(count) $(why)" "1 Recording saved and copied The screen has another size now"
    # With another scale too, as Hyprland can give frames in the old shape until then.
    second 1.25 1600x900 1
    there; move_one "x = 1300, y = 300"; colour_of_one "#204060"; there; grim -o SECOND /tmp/turned.png
    begin_there screen; end
    check "a turned screen is as one sees it" "$(seen facts | cut -d' ' -f1) $(seen at 300 400)" "900x1600 $(colour /tmp/turned.png 300 400)"
    begin_there screen
    hyprctl output remove SECOND > /dev/null; wait_for 0 recording; sleep 0.5
    check "it ends when the screen is unplugged" "$(count) $(why)" "3 Recording saved and copied The screen was unplugged or switched off"
    gone ;;
twice)
    changing; point 1270 710
    cat > ~/.config/mgem/shortcuts.json <<< '{"keys": {"record_screen": ["SUPER + CTRL + Print"]}}'; sleep 2
    begin part; begin part; begin part; choosing; sleep 1
    check "of three at once one is there" "$(capture) $(layer mgem-capture) $(recording)" "1 1 0"
    type -k Escape; wait_for 0 capture; sleep 0.5
    check "Escape leaves" "$(recording) $(sign)" "0 none"
    gone "of the choice"
    type -M logo -M shift -k Print -m shift -m logo; choosing; sleep 2
    check "Super+Shift+Print lets one choose" "$(layer mgem-capture)" 1
    type -M logo -M shift -k p -m shift -m logo; wait_for 0 capture; sleep 0.3
    check "and Super+Shift+P ends that" "$(layer mgem-capture) $(recording) $(count)" "0 0 0"
    type -M logo -M ctrl -k Print -m ctrl -m logo; wait_for shown sign; sleep 0.5
    check "another key records the screen" "$(recording)" 1
    begin screen; wait_for 0 recording; sleep 0.3
    check "whichever is pressed ends it" "$(count) $(recording)" "1 0"
    begin part; begin part; choosing; drag 100 100 500 400; wait_for shown sign; sleep 0.5
    type -M logo -M shift -k p -m shift -m logo; wait_for 0 recording; sleep 0.3
    check "with Super+Shift+P too" "$(count)" 2
    begin_part; sleep 0.3; kill "$(recorders)"; sleep 0.5
    check "told to end, it leaves nothing" "$(count) $(sign)" "2 none"
    gone
    mgem-screenshot record 2> /dev/null; check "it has to be said what" "$?" 2
    mgem-screenshot record colour 2> /dev/null; check "and not a colour" "$?" 2 ;;
start)
    changing; point 1270 710
    mgem-screenshot 2> /tmp/start.log & wait_for 1 windows mgem-screenshot; sleep 1
    type -k Tab -k Tab -k Tab -k Return; choosing
    check "its button lets one choose" "$(layer mgem-capture) $(windows mgem-screenshot)" "1 0"
    drag 100 100 500 400; wait_for shown sign; sleep 0.5
    end
    check "a recording of that" "$(count) $(seen facts | cut -d' ' -f1)" "1 400x300"
    echo '{"screenshotDelay": 2}' > "$settings"; sleep 1
    mgem-screenshot 2>> /tmp/start.log & wait_for 1 windows mgem-screenshot; sleep 1
    type -k Tab -k Tab -k Tab -k Tab -k Tab -k Return; sleep 1.2
    check "after its seconds" "$(layer mgem-countdown) $(recording)" "1 0"
    wait_for shown sign; sleep 0.5; end
    check "the screen" "$(count) $(seen facts | cut -d' ' -f1)" "2 1280x720"
    check "without complaints" "$(complaints /tmp/start.log)" ""
    gone
    mgem-screenshot play "$folder/none.gif" 2> /dev/null; check "nothing is played that is not there" "$?" 1
    echo '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="200"><path fill="#ff00ff" d="M0 0h300v200H0z"/></svg>' \
        > "$folder/svg.gif"
    cp "$(ls "$folder"/recording_*.gif | head -1)" /tmp/elsewhere.gif
    for file in "$folder/svg.gif" /tmp/elsewhere.gif "$(ls "$folder"/recording_*.gif | head -1)"; do
        mgem-screenshot play "$file" 2> /dev/null & wait_for 1 windows mgem-screenshot; sleep 1.2
        grim "/tmp/$(basename "$file").png"; type -k Escape; wait_for 0 windows mgem-screenshot
    done
    # In the middle of the window, where all but words are paper.
    middle() { colour "/tmp/$(basename "$1").png" 640 330; }
    check "nor what is no GIF, or from elsewhere" "$(middle svg.gif) $(middle elsewhere.gif)" "fafafa fafafa"
    check "but what was recorded" "$([ "$(middle "$(ls "$folder"/recording_*.gif | head -1)")" != fafafa ] && echo so)" so ;;
longest)
    ON=WAYLAND-1 quickshell --path /mgem/tests/moving.qml > /dev/null 2>&1 & sleep 2
    begin screen; sleep 3
    most=0 began=$SECONDS
    while [ "$(recording)" = 1 ]; do
        now="$(awk '/VmRSS/ { print int($2 / 1024) }' "/proc/$(recorders)/status" 2> /dev/null)"
        [ "${now:-0}" -le "$most" ] || most="$now"
        [ "$((SECONDS - began))" -lt 80 ] || break
        sleep 0.5
    done
    sleep 1
    echo "$most MB of memory, $((SECONDS - began + 3)) seconds, $(stat -c %s "$(newest)") bytes"
    check "it ends by itself" "$(count) $(told | grep -c -E 'It has reached (60 seconds|50 MB), the most that one can have')" "1 1"
    check "its memory is bounded" "$([ "$most" -gt 0 ] && [ "$most" -lt 100 ] && echo so || echo "$most")" so
    check "it is no larger than is said" "$([ "$(stat -c %s "$(newest)")" -lt 51000000 ] && echo so)" so
    gone ;;
*) sed -n '4,/^set/s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
exit "$failed"
