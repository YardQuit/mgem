#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how pictures are read and shown. The parts:
#   pictures.sh read     the script that reads them, and its sandbox, in "dev session"
#   pictures.sh window   the viewer, in "dev session"
#   pictures.sh menus    its menus in the bar at the top, in "dev session"
#   pictures.sh wheel    zooming with the wheel, and two fingers on a touchpad, in "dev session"
#   pictures.sh grid     all pictures of a folder, in "dev session"
# A session is one on a screen of 1280 x 720 at scale 1, which gives it "point", "click",
# "double" and "type". The sandbox needs a container without SELinux's separation.
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

# Makes a PNG of one colour: path width height red green blue
plain() {
    python3 -I - "$@" <<'PY'
import struct, sys, zlib
path, (width, height, *colour) = sys.argv[1], map(int, sys.argv[2:])
part = lambda name, data: struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                       + part(b"IDAT", zlib.compress((b"\0" + bytes(colour) * width) * height, 1)) + part(b"IEND", b""))
PY
}

read_part() {
    local work kept script=/mgem/qml/Mgem/Pictures/read.py
    work="$(mktemp -d)"; kept="$work/kept"
    get() { python3 -I "$script" "file://$work/$1" "$kept" "${@:2}" 2> "$work/err"; }
    size() { file -b "$1" | grep -oE '[0-9]+ x [0-9]+' | head -1; }
    plain "$work/photo.png" 6000 4000 200 100 50
    plain "$work/small.png" 300 200 200 100 50

    local one two
    one="$(get photo.png 1200 1200 fit)"
    check "a picture is made to fit" "$(size "$one") ${one##*-}" "1200 x 800 6000x4000.png"
    check "or to cover" "$(size "$(get photo.png 1200 1200 cover)")" "1800 x 1200"
    check "but no larger than it is" "$(size "$(get small.png 1200 1200 fit)")" "300 x 200"
    check "its colour stays" "$(python3 -I -c 'import sys, gi; gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf
print(*GdkPixbuf.Pixbuf.new_from_file(sys.argv[1]).get_pixels()[:3])' "$one")" "200 100 50"
    echo '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10"><rect width="20" height="10"/></svg>' > "$work/a.svg"
    check "a drawing is drawn at the size asked for" "$(size "$(get a.svg 1200 1200 fit)")" "1200 x 600"

    # One that was read before is not read again, until it changes.
    touch -d "2020-01-01" "$one"
    two="$(get photo.png 1200 1200 fit)"
    check "a picture is read once" "$two $(find "$one" -newermt 2021-01-01)" "$one $one"
    plain "$work/photo.png" 600 400 1 2 3
    two="$(get photo.png 1200 1200 fit)"
    check "and again when it has changed" "${two##*-}" 600x400.png

    echo "no picture" > "$work/text.png"; head -c 200 "$work/small.png" > "$work/damaged.png"; mkfifo "$work/pipe.png"
    local wrong
    for wrong in text damaged pipe none; do
        two="$(timeout 20 python3 -I "$script" "file://$work/$wrong.png" "$kept" 100 100 fit 2> /dev/null)"
        check "no picture comes of $wrong" "$? $two" "1 "
    done
    # The picture of an account: a square of 192, with nothing else of the file.
    face() { python3 -I "$script" --face "file://$work/$1" "$work/face.png" "${@:2}" 2> /dev/null; echo $?; }
    colour() { python3 -I -c 'import sys, gi; gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf
face = GdkPixbuf.Pixbuf.new_from_file(sys.argv[1])
places = [y * face.get_rowstride() + x * face.get_n_channels() for x, y in ((1, 1), (190, 1), (1, 190), (190, 190))]
print(*sorted({face.get_pixels()[at:at + 3].hex() for at in places}))' "$work/face.png"; }
    python3 -I - "$work/told.png" <<'PY'
import struct, sys, zlib
part = lambda name, data: struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
rows = b"".join(b"\0" + b"\xff\0\0" * 900 + b"\0\0\xff" * 600 for _ in range(600))
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 1500, 600, 8, 2, 0, 0, 0))
    + part(b"tEXt", b"Comment\0taken at home") + part(b"tEXt", b"MGEM drawing\0fox") + part(b"IDAT", zlib.compress(rows)) + part(b"IEND", b""))
PY
    check "a square is cut out" "$(face told.png 0.6 0 0.4) $(size "$work/face.png") $(colour)" "0 192 x 192 0000ff"
    check "with nothing else of the file" "$(grep -ac "tEXt\|home\|fox" "$work/face.png")" 0
    check "from the other end" "$(face told.png 0 0.2 0.2) $(colour)" "0 ff0000"
    check "one beyond the edges is moved in" "$(face told.png 3 -2 0.3) $(colour)" "0 0000ff"
    check "one that is too large is made to fit" "$(face told.png 0 0 1) $(size "$work/face.png") $(colour)" "0 192 x 192 ff0000"
    check "a small one is made larger" "$(face small.png 0 0 0.1) $(size "$work/face.png") $(colour)" "0 192 x 192 c86432"
    python3 -I "$script" --face - "$work/face.png" owl < "$work/a.svg"
    check "a drawing says which it is" "$? $(size "$work/face.png") $(grep -ac "MGEM drawing.owl" "$work/face.png")" "0 192 x 192 1"
    check "no picture is made of text, and the one before stays" "$(face text.png 0 0 1) $(grep -ac owl "$work/face.png")" "1 1"
    check "none is left half done" "$(find "$work" -name '*.part' | wc -l)" 0
    check "nothing is left half done" "$(find "$kept" -name '*.part' | wc -l)" 0
    # A small memory that is the container's own, filled to the end. In one from "unshare" the sandbox does not start.
    local tiny=/dev/shm/tiny
    mkdir "$tiny"; head -c 200M /dev/zero > /dev/shm/full 2> /dev/null
    python3 -I "$script" "file://$work/small.png" "$tiny" 300 200 fit > /dev/null 2>&1
    check "that there is no room is told apart, and nothing is left there" "$? $(find "$tiny" -type f | wc -l)" "5 0"
    rm /dev/shm/full
    check "with room again it is read" "$(size "$(python3 -I "$script" "file://$work/small.png" "$tiny" 300 200 fit)")" "300 x 200"
    rm -r "$tiny"
    check "nobody else can look into the folder" "$(stat -c %a "$kept")" 700

    # What a reader that was killed has left goes with the next one; that of one at work stays.
    touch "$kept/999999999.part" "$kept/$$.part"
    get small.png 50 50 fit > /dev/null
    check "what a killed one has left is taken away" "$(cd "$kept" && echo *.part)" "$$.part"
    rm "$kept/$$.part"
    # Several at once in one folder, as the desktop and the lock screen do it. Old files make them tidy up.
    local n good=0 round
    for n in $(seq 12); do plain "$work/many$n.png" 300 200 "$n" 0 0; done
    for round in $(seq 5); do
        for n in $(seq 8); do truncate -s 100M "$kept/$(printf '%064d' $((round * 10 + n)))-1x1.png"; done
        for n in $(seq 12); do get "many$n.png" 90 "$((90 + round))" fit > "$work/out$n" && echo "$n" >> "$work/good" & done
        wait
    done
    good="$(wc -l < "$work/good")"
    check "readers do not disturb one another" "$good" 60

    # Those of one file can be taken away, by whichever way to it.
    plain "$work/covered é.png" 300 200 1 2 3; ln -s "covered é.png" "$work/way.png"
    one="$(get "covered%20%C3%A9.png" 50 50 fit)"; two="$(get way.png 60 60 cover)"
    local kept_too shared="$work/cache/thumbnails" name
    kept_too="$(get small.png 50 50 fit)"
    mkdir -p "$shared/large" "$shared/fail/program"
    for name in "covered%20%C3%A9" way small; do
        name="$(printf 'file://%s' "$work/$name.png" | md5sum | cut -d' ' -f1)"
        touch "$shared/large/$name.png" "$shared/fail/program/$name.png"
    done
    XDG_CACHE_HOME="$work/cache" python3 -I "$script" --forget "$kept" "$work/way.png" "$work/small.png" "$work/none.png"
    check "forgotten, a file has no small pictures" "$? $(ls "$one" "$two" 2> /dev/null | wc -l)" "0 0"
    check "nor in other programs, but another file has" "$(find "$shared" -name '*.png' | wc -l) $(ls "$kept_too" | wc -l)" "2 1"

    # GIO's words are translated where the system's language is another one.
    mkdir "$work/german"
    printf '%s\n' '#!/usr/bin/sh' '[ "$LC_ALL" = C.UTF-8 ] && u=uri t=type d=directory || u=Adresse t=Typ d=Ordner' \
        'echo "$u: file:///there"; echo "$t: $d"' > "$work/german/gio"
    printf '%s\n' '#!/usr/bin/sh' 'echo "$MGEM_FOLDER"' > "$work/german/quickshell"
    chmod +x "$work/german/"*
    check "the programs start in any language" "$(unset LC_ALL; PATH="$work/german:$PATH" /mgem/bin/mgem-pictures /x
        PATH="$work/german:$PATH" /mgem/bin/mgem-files /x)" $'file:///there\nfile:///there'

    # Every process that reads is looked at while it does.
    plain "$work/large.png" 9000 7000 9 8 7
    python3 -I /mgem/tests/closed_in.py python3 -I "$script" "file://$work/large.png" "$kept" 500 500 fit > "$work/seen"
    check "the picture is read in a sandbox" "$(grep glycin- "$work/seen" | sort -u)" \
        "glycin-image-rs net=own mnt=own user=own pid=own seccomp=yes home=hidden memory=4000000000"
    # Without bubblewrap there is to be no picture, rather than one read without it.
    mkdir "$work/bin"; printf '#!/usr/bin/sh\nexit 1\n' > "$work/bin/bwrap"; chmod +x "$work/bin/bwrap"
    two="$(PATH="$work/bin:$PATH" python3 -I "$script" "file://$work/small.png" "$kept" 77 77 fit 2> /dev/null)"
    check "and not at all without one" "$? $two" "1 "
}

grid_part() {
    title() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
    colour() { grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | xargs; }
    wait_for() { local i; for i in $(seq 40); do [ "$("${@:2}")" = "$1" ] && break; sleep 0.2; done; }
    local at=~/Pictures n
    mkdir -p "$at/trip/day one" "$at/.hidden" "$at/locked"
    plain "$at/new.png" 400 300 200 0 0
    plain "$at/trip/wide.png" 5000 2500 0 200 0; touch -d 2024-01-02 "$at/trip/wide.png"
    plain "$at/trip/day one/a b.png" 300 400 0 0 200; touch -d 2024-01-01 "$at/trip/day one/a b.png"
    echo "no picture" > "$at/damaged.png"; touch -d 2023-06-01 "$at/damaged.png"
    plain "$at/.hidden/secret.png" 40 30 1 2 3
    for n in $(seq 30); do plain "$at/trip/old$n.png" 60 40 90 90 "$n"; touch -d "2020-01-$n" "$at/trip/old$n.png"; done
    chmod 0 "$at/locked"
    mgem-pictures > /tmp/pictures.log 2>&1 &
    wait_for Pictures title; point 700 690
    local x y w; read -r x y w < <(hyprctl -j clients | jq -r '.[0] | "\(.at[0]) \(.at[1]) \(.size[0])"')
    # Five in a row, the newest first.
    place() { echo $((x + 14 + (w - 40) / 5 * $1 + (w - 40) / 10)) $((y + 145)); }
    wait_for "0 0 200" colour $(place 2)
    sleep 0.5; grim /mgem/.project/tools/check/tmp-pictures-grid.png 2> /dev/null
    check "it begins with all of them, the newest first" "$(title): $(colour $(place 0)), $(colour $(place 1)), $(colour $(place 2))" \
        "Pictures: 200 0 0, 0 200 0, 0 0 200"
    type -k Right -k Return; wait_for "0 200 0" colour 640 380
    check "Return opens one" "$(title) $(colour 640 380)" "wide.png 0 200 0"
    type -k Right; wait_for "0 0 200" colour 640 380
    check "and the next is that of another folder" "$(title)" "a b.png"
    type h; wait_for "0 200 0" colour 640 380; one="$(title)"
    type l; wait_for "0 0 200" colour 640 380
    check "H and L are the arrows" "$one $(title)" "wide.png a b.png"
    type k; wait_for "0 200 0" colour 640 380; one="$(title)"
    type j; wait_for "0 0 200" colour 640 380
    check "and so are K and J" "$one $(title)" "wide.png a b.png"
    type -k Escape; sleep 0.6
    check "Escape goes back to all" "$(title)" Pictures
    type -k Return; sleep 0.6
    check "with the last one selected" "$(title)" "a b.png"
    type g; sleep 0.5; type hh -k Return; sleep 0.6; one="$(title)"
    type g; sleep 0.5; type ljk -k Return; sleep 0.6
    check "the letters choose among all of them too" "$one $(title)" "new.png wide.png"
    type g; sleep 0.5; point $(place 0); double; sleep 0.6
    check "two clicks open one" "$(title)" new.png
    point $((x + 14)) $((y + 14)); click; sleep 0.6
    check "the close box goes back to all" "$(title)" Pictures
    type -k End; sleep 2.5; grim /mgem/.project/tools/check/tmp-pictures-end.png 2> /dev/null
    type -k Return; sleep 0.6
    check "the oldest is the last, and nothing hidden is there" "$(title)" old1.png
    type -k Escape; sleep 0.4; type -k Escape; sleep 0.8
    check "from all of them Escape closes it" "$(title)" ""
    check "small ones stay for the next time" "$([ "$(find ~/.cache/mgem/pictures -name '*.png' | wc -l)" -gt 10 ] && echo yes)" yes
    check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/pictures.log | grep -vE 'locale|Cannot open')" ""
}

wheel_part() {
    title() { hyprctl -j clients | jq -r '.[0].title'; }
    colour() { grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | xargs; }
    export XDG_CURRENT_DESKTOP=MGEM:Hyprland
    local x y w h i green="0 200 0" paper="250 250 250"
    # Green above and red below, so that it shows when the picture moves.
    mkdir -p ~/Pictures/some
    python3 -c 'import struct, sys, zlib
def part(kind, data): return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
rows = (b"\0" + bytes((0, 200, 0)) * 2000) * 500 + (b"\0" + bytes((200, 0, 0)) * 2000) * 500
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 2000, 1000, 8, 2, 0, 0, 0))
    + part(b"IDAT", zlib.compress(rows)) + part(b"IEND", b""))' ~/Pictures/some/two.png
    mgem-pictures ~/Pictures/some/two.png > /tmp/pictures.log 2>&1 &
    for i in $(seq 30); do [ "$(title)" = two.png ] && break; sleep 0.2; done; sleep 1.5
    read -r x y w h < <(hyprctl -j clients | jq -r '.[0] | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"')
    local high="$((x + w / 2)) $((y + 60))" middle="$((x + w / 2)) $((y + h / 2 + 60))"
    point $((x + w / 2)) $((y + h / 2 - 40))
    check "the whole picture is there" "$(colour $high) $(colour $middle)" "$paper 200 0 0"
    outer_hold wheel -4
    check "the wheel zooms in" "$(colour $high)" "$green"
    outer_hold wheel 8
    check "the wheel zooms out" "$(colour $high)" "$paper"
    # The picture still fits a window that is enlarged after it.
    type -k 0; outer pointer scroll 0 30
    hyprctl dispatch 'hl.dsp.window.move({ x = 60, y = 60, relative = false })' > /dev/null
    hyprctl dispatch 'hl.dsp.window.resize({ x = 1160, y = 620, relative = false })' > /dev/null; sleep 0.8
    check "a tilted wheel does not zoom" "$(colour 90 330)" "$green"
    # Hyprland makes a wheel of fingers here, so they are tried in a window beside it, on the outer screen.
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null
    WAYLAND_DISPLAY=wayland-0 mgem-pictures ~/Pictures/some/two.png > /tmp/outer.log 2>&1 &
    export WAYLAND_DISPLAY=wayland-0; sleep 2.5
    wlrctl pointer move -5000 -5000; wlrctl pointer move 640 330; sleep 0.3
    hold wheel -6; grim /mgem/.project/tools/check/tmp-fingers.png 2> /dev/null
    check "enlarged, the upper half is under the pointer" "$(colour 640 330)" "$green"
    hold fingers 20
    check "two fingers move it" "$(colour 640 330)" "200 0 0"
    hold fingers -20
    check "and back, without zooming" "$(colour 640 330)" "$green"
    check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/pictures.log | grep -vE 'locale|Cannot open')" ""
}

menus_part() {
    title() { hyprctl -j clients | jq -r '.[0].title // empty'; }
    colour() { grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | xargs; }
    export XDG_CURRENT_DESKTOP=MGEM:Hyprland
    mkdir -p ~/Pictures/some
    plain ~/Pictures/some/1.png 2000 1000 0 200 0
    plain ~/Pictures/some/2.png 400 300 200 0 0
    mgem-pictures ~/Pictures/some/1.png > /tmp/pictures.log 2>&1 &
    local i x y w h; for i in $(seq 30); do [ "$(title)" = 1.png ] && break; sleep 0.2; done; sleep 1.5
    read -r x y w h < <(hyprctl -j clients | jq -r '.[0] | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"')
    # Lines of the menu that View in the bar opens, counted from the top. Lines without a use are left out.
    view() { point 143 14; click; sleep 0.5; for i in $(seq "$1"); do type -k Down; done; type -k Return; sleep 0.6; }
    view 3
    point 143 14; click; sleep 0.5; grim /mgem/.project/tools/check/tmp-pictures-menu.png 2> /dev/null; type -k Escape
    view 3
    check "View in the bar zooms in" "$(colour $((x + w / 2)) $((y + 60)))" "0 200 0"
    view 1
    check "and shows all pictures" "$(title)" Pictures
    point 88 14; click; sleep 0.5; type -k Up; type -k Return; sleep 1
    check "File in the bar closes it" "$(title)" ""
    check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/pictures.log | grep -vE 'locale|Cannot open')" ""
}

window_part() {
    title() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
    colour() { grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | xargs; }
    # Asks until something is so, for at most six seconds.
    wait_for() { local i; for i in $(seq 30); do [ "$("${@:2}")" = "$1" ] && break; sleep 0.2; done; }
    export XDG_CURRENT_DESKTOP=MGEM:Hyprland
    mkdir -p ~/Pictures/some
    plain ~/Pictures/some/1.png 400 300 200 0 0
    plain ~/Pictures/some/2.png 5000 2500 0 200 0
    plain ~/Pictures/some/10.png 400 300 0 0 200
    echo "no picture" > ~/Pictures/some/3.png; echo text > ~/Pictures/some/4.txt
    local sums; sums="$(cd ~/Pictures/some && md5sum -- *)"

    check "a picture opens in the viewer" "$(gio mime image/webp | head -1 | grep -o 'mgem-pictures.desktop')" mgem-pictures.desktop
    gio open ~/Pictures/some/2.png > /tmp/pictures.log 2>&1 &
    wait_for 2.png title; point 700 400; wait_for "0 200 0" colour 640 380
    check "the picture is shown" "$(title) $(colour 640 380)" "2.png 0 200 0"
    [ -n "$(title)" ] || { cat /tmp/pictures.log; exit 1; }
    # Wider than high, so there is paper above and below it.
    local x y w h; read -r x y w h < <(hyprctl -j clients | jq -r '.[0] | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"')
    check "the whole of it" "$(colour $((x + w / 2)) $((y + 60)))" "250 250 250"
    grim /mgem/.project/tools/check/tmp-picture.png 2> /dev/null
    type r; type -M ctrl -k l -m ctrl; sleep 0.3
    check "it turns" "$(colour $((x + 40)) $((y + h / 2))) $(colour $((x + w / 2)) $((y + 70)))" "250 250 250 0 200 0"
    type -M ctrl -k h -m ctrl; sleep 0.3
    check "and back" "$(colour $((x + 40)) $((y + h / 2))) $(colour $((x + w / 2)) $((y + 70)))" "0 200 0 250 250 250"
    type -k 1; sleep 1.5
    check "it can be shown at its own size" "$(colour $((x + 40)) $((y + 70)))" "0 200 0"
    check "and is then read whole" "$(file -b "$XDG_RUNTIME_DIR"/mgem-pictures.*/*.png | grep -c '5000 x 2500')" 1
    grim /mgem/.project/tools/check/tmp-picture-large.png 2> /dev/null

    type -k Left; wait_for "200 0 0" colour 640 380
    check "back to the one before" "$(title) $(colour 640 380)" "1.png 200 0 0"
    type -k Left; sleep 0.3
    check "there is none before the first" "$(title)" 1.png
    type -k Right -k Right; sleep 1
    check "a damaged one shows nothing old" "$(title) $(colour 640 200)" "3.png 250 250 250"
    grim /mgem/.project/tools/check/tmp-picture-damaged.png 2> /dev/null
    type -k Right; wait_for "0 0 200" colour 640 380
    check "numbers count as such, and text is left out" "$(title) $(colour 640 380)" "10.png 0 0 200"

    # Gone on and come back before either can be shown.
    type -k Left -k Left -k Right -k Right -k Left -k Left; wait_for "0 200 0" colour 640 380; sleep 1
    check "quick steps end at a picture" "$(title) $(colour 640 380)" "2.png 0 200 0"
    # A PNG that the reader has taken away is read again.
    rm "$XDG_RUNTIME_DIR"/mgem-pictures.*/*.png
    type -k 1; sleep 2; type -k 0; sleep 1
    rm "$XDG_RUNTIME_DIR"/mgem-pictures.*/*-5000x2500.png; type -k Left; wait_for "200 0 0" colour 640 380
    check "one that is gone is read again" "$(title) $(colour 640 380)" "1.png 200 0 0"
    type -k Right -k Right -k Right; wait_for "0 0 200" colour 640 380

    rm ~/Pictures/some/10.png; sleep 1.5; type -k Left; sleep 0.5
    check "one that is taken away leaves its place" "$(title)" 3.png
    type -k Left; wait_for "0 200 0" colour 640 380
    point 640 380; click right; sleep 0.5
    grim /mgem/.project/tools/check/tmp-picture-menu.png 2> /dev/null
    type -k Up -k Return; sleep 0.5
    check "it becomes the wallpaper" "$(jq -r .wallpaper ~/.config/mgem/settings.json)" "$HOME/Pictures/some/2.png"
    type -k Escape; sleep 0.7
    check "the window closes" "$(title)" ""
    check "and leaves nothing" "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'mgem-pictures*')" ""
    wait_for "0 200 0" colour 640 600
    check "the wallpaper is shown" "$(colour 640 600)" "0 200 0"
    check "no file was changed" "$(cd ~/Pictures/some && md5sum -- *)" "$(grep -v 10.png <<< "$sums")"
    check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/pictures.log | grep -vE 'locale|Cannot open: .*/mgem-pictures')" ""
}

case "$1" in
    read) read_part ;;
    window) window_part ;;
    wheel) wheel_part ;;
    menus) menus_part ;;
    grid) grid_part ;;
esac
exit "$failed"
