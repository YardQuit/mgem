#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks mgem-frame, the frame on other programs, in a real MGEM session on a screen of
# 1280 x 720 at scale 1. The parts do not depend on each other:
#   frame.sh mouse      close, full, moving, changing size, and what covers a title
#   frame.sh modes      the frame in each mode, and on dialogs
#   frame.sh programs   which programs get a frame: GTK and Qt
#   frame.sh gliff      a program that gets a frame over its own header bar, as Gliff does
#   frame.sh x11        the same with programs of X11
#   frame.sh covered    a menu of X11 over a title, and a window that is kept out of pictures
#   frame.sh alike      the title and sizer beside those of MGEM's own windows
#   frame.sh titles SCALE STYLE...   the styles of the title in both, pixel by pixel
#   frame.sh tiled      the style in a grid, and what is done without one
#   frame.sh tall       windows that open as high as the screen
#   frame.sh reload     a change of the look, and the plugin taken out and put in again
set -uo pipefail
failed=0
here="$(cd "$(dirname "$0")" && pwd)"
plugin=/usr/lib64/mgem/mgem-frame.so
shot=/tmp/frame.png
settings=~/.config/mgem/settings.json
# Hyprland's notices would cover the titles.
hyprctl dismissnotify > /dev/null
# Without a shadow the desk has one colour up to the windows.
echo '{"shadow": 0}' > "$settings"; sleep 1

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Prints a value of the window with a title that begins so.
of() { hyprctl -j clients | jq -c --arg title "$1" "[.[] | select(.title | startswith(\$title))][0] | $2"; }
# Whether each of four numbers is as expected, but for the few pixels that a drag begins with.
near() { jq -nc --argjson a "$1" --argjson b "$2" '[$a, $b | flatten] | transpose | all((.[0] - .[1]) | fabs < 8)'; }
run() { hyprctl eval "hl.exec_cmd([[$1]])" > /dev/null; sleep "${2:-1.2}"; }
act() { hyprctl eval "$1" > /dev/null; sleep 0.4; }
open() { run "${4:-} python3 $here/frame.py window $1 '$2' ${3:-}" 1.5; }
terminal() { run "kitty --title '$1' -o confirm_os_window_close=0 -o initial_window_width=500 -o initial_window_height=300 -o remember_window_size=no sleep 100"; }
put() { act "hl.dispatch(hl.dsp.window.move({ x = $2, y = $3, window = 'title:^$1' }))"; }
focus() { act "hl.dispatch(hl.dsp.focus({ window = 'title:^$1' }))"; }
colour() { python3 "$here/frame.py" colour "$shot" "$1" "$2"; }
# Prints the room that is taken over the contents of a window, up to its line. Only for a window
# with nothing over or beside it.
title() {
    local x y
    read -r x y < <(of "$1" '"\(.at[0]) \(.at[1])"' | tr -d '"')
    grim "$shot"
    python3 "$here/frame.py" room "$shot" $((x + 40)) "$y" 4fc36b
}

mouse() {
    terminal First
    put First 300 200
    check "a window has its own size inside the frame" "$(of First .size)" "[500,300]"

    drag 400 186 500 236
    check "the title moves it" "$(near "$(of First .at)" "[400,250]")" true
    put First 400 250
    drag 892 559 942 599
    check "the sizer changes its size" "$(near "$(of First '[.at, .size]')" "[[400,250],[550,340]]")" true
    act "hl.dispatch(hl.dsp.window.resize({ x = 550, y = 340, window = 'title:^First' }))"
    put First 400 250

    # Where the full box is: at the right end of the title.
    point 936 236; click
    check "the full box fills the screen" "$(of First .fullscreen)" 1
    read -r x y w < <(of First '"\(.at[0]) \(.at[1]) \(.size[0])"' | tr -d '"')
    check "and the title stays" "$((y > 40))" 1
    point $((x + w - 14)) $((y - 14)); click
    check "and again puts it back" "$(of First '[.fullscreen, .at, .size]')" "[0,[400,250],[550,340]]"

    drag 414 236 600 400
    check "letting go beside the close box does nothing" "$(of First .at)" "[400,250]"

    terminal Second
    put Second 420 260
    focus First
    # The first is under the second there, and its title is free.
    point 700 226; click
    check "a click on the title takes the window to the front" "$(hyprctl -j activewindow | jq -r .title)" First
    focus Second
    act "hl.dispatch(hl.dsp.window.bring_to_top())"
    put Second 380 220
    point 414 236; click
    check "a window over the close box keeps it" "$(of First .title)" '"First"'
    put Second 20 400

    point 414 236; click right
    check "the right button does not close" "$(of First .title)" '"First"'
    point 414 236; click; sleep 0.5
    check "the close box closes" "$(of First .title)" null
    check "and only that one" "$(of Second .title)" '"Second"'

    put Second 300 200
    run mgem-lock 2
    point 314 186; click
    check "nothing is closed under the locked screen" "$(of Second .title)" '"Second"'
}

modes() {
    terminal Terminal
    put Terminal 300 200
    check "a desktop has the full frame" "$(title Terminal)" 28
    grim "$shot"
    check "with paper in the title" "$(colour 330 175)" ffffff
    mgem mode grid; sleep 0.6
    check "a grid has a title" "$(of Terminal '.at[1]')" 67
    grim "$shot"
    check "black on the one in use" "$(colour 100 45)" 000000
    mgem titles; sleep 1.2
    check "without titles there is none" "$(of Terminal '.at[1]')" 41
    mgem titles; sleep 1.2
    check "and it comes back" "$(of Terminal '.at[1]')" 67
    mgem mode strip; sleep 0.6
    check "a strip has one too" "$(of Terminal '.at[1]')" 67
    act "hl.dispatch(hl.dsp.window.fullscreen({ mode = 'fullscreen', window = 'title:^Terminal' }))"
    check "a full screen has no title" "$(of Terminal '[.at, .size]')" "[[0,0],[1280,720]]"
    act "hl.dispatch(hl.dsp.window.fullscreen({ mode = 'fullscreen', window = 'title:^Terminal' }))"
    check "and gives it back" "$(of Terminal '.at[1]')" 67
    mgem mode desktop; sleep 0.6
    check "back on the desktop in its place" "$(of Terminal '[.at, .size]')" "[[300,200],[500,300]]"

    act "hl.dispatch(hl.dsp.focus({ workspace = 5 }))"
    open dialog Main "300 150"
    put Main 100 100
    put Ask 700 300
    check "a dialog has a title" "$(title Ask)" 28
    grim "$shot"
    read -r x y w h < <(of Ask '"\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"' | tr -d '"')
    check "and no edge with a sizer" "$(colour $((x + w / 2)) $((y + h)))" 000000
    read -r x y w h < <(of Main '"\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"' | tr -d '"')
    check "its window has one" "$(colour $((x + w / 2)) $((y + h + 8)))" ffffff

    run mgem-files 1.5
    read -r x y w < <(of Home/ '"\(.at[0]) \(.at[1]) \(.size[0])"' | tr -d '"')
    put Home/ 500 80
    check "MGEM's own windows get none" "$(title Home/)" 0
}

# One at a time in the same place, each on a free desk: what it is, its title, the room expected.
look() {
    put "$2" 400 300
    check "$1" "$(title "$2")" "$3"
    act "hl.dispatch(hl.dsp.window.close({ window = 'title:^$2' }))"
}

programs() {
    open gtk3 Plain3; look "GTK 3 without a header bar" Plain3 28
    open gtk4 Plain4; look "GTK 4 without a header bar" Plain4 28
    open qt Qt; look "Qt" Qt 28
    open header3 Header3; look "GTK 3 with its own header bar keeps it" Header3 0
    open header4 Header4; look "GTK 4 with its own header bar keeps it" Header4 0
    open adwaita Adwaita; look "libadwaita keeps its own" Adwaita 0
}

gliff() {
    open toolbar Gliff "500 300" APP_ID=gliff
    put Gliff 300 200
    check "it has the full frame" "$(title Gliff)" 28
    grim "$shot"
    check "GTK rounds no corner inside it" "$(colour 300 499) $(colour 799 499)" "203040 203040"
    check "and casts no shadow around it" "$(colour 296 350)" 4fc36b
    drag 799 350 860 350
    check "GTK's own edge changes no size" "$(of Gliff '[.at, .size]')" "[[300,200],[500,300]]"
    drag 792 509 842 549
    check "the sizer does" "$(near "$(of Gliff '[.at, .size]')" "[[300,200],[550,340]]")" true
    act "hl.dispatch(hl.dsp.window.resize({ x = 500, y = 300, window = 'title:^Gliff' }))"
    put Gliff 300 200

    # The button at the right end of its header.
    point 777 223; click; sleep 0.6
    check "its own button fills the screen" "$(of Gliff '[.at, .size]')" "[[0,0],[1280,720]]"
    grim "$shot"
    check "with neither frame nor header" "$(colour 640 1) $(colour 640 718)" "203040 203040"
    act "hl.dispatch(hl.dsp.window.fullscreen({ mode = 'fullscreen', window = 'title:^Gliff' }))"
    check "and it comes back in its place" "$(of Gliff '[.at, .size]')" "[[300,200],[500,300]]"
    check "with its frame" "$(title Gliff)" 28

    mgem mode strip; sleep 0.6
    check "a strip has a title" "$(of Gliff '.at[1]')" 67
    mgem mode grid; sleep 0.6
    check "a grid has one" "$(of Gliff '.at[1]')" 67
    mgem titles; sleep 1.2
    check "without titles there is none" "$(of Gliff '.at[1]')" 41
    mgem titles; mgem mode desktop; sleep 1.2
    put Gliff 300 200
    point 314 186; click; sleep 0.5
    check "the close box closes it" "$(of Gliff .title)" null

    open toolbar Other "" APP_ID=other; look "another program made the same way keeps its own" Other 0
    act "hl.window_rule({ match = { class = '^[Gg]liff$' }, ['mgem_frame:always'] = true })"
    open header3 XGliff "" "APP_ID=gliff GDK_BACKEND=x11"
    check "a program of X11 that the rule is for" "$(of XGliff '[.class, .xwayland]')" '["Gliff",true]'
    look "keeps its own too" XGliff 0
}

x11() {
    run "xterm -title XTerm -e sleep 100" 2; look "a program of X11" XTerm 28
    open gtk3 X3 "" GDK_BACKEND=x11; look "GTK 3 over X11" X3 28
    open header3 XHeader "" GDK_BACKEND=x11; look "GTK 3 over X11 with its own header bar" XHeader 0
}

covered() {
    terminal Terminal
    put Terminal 300 200
    run "GDK_BACKEND=x11 python3 $here/frame.py window menu 290 160" 2
    focus Terminal
    check "the menu is over the close box" "$(of Menu '[.at, .xwayland]')" "[[290,160],true]"
    point 314 186; click; sleep 0.5
    check "a click on the menu does not close the window" "$(of Terminal .title)" '"Terminal"'
    act "hl.dispatch(hl.dsp.focus({ workspace = 5 }))"

    # Where the name is, the paper covers the lines. The first is seven pixels down.
    terminal Open
    put Open 300 200
    grim "$shot"
    check "a name covers the lines" "$(colour 525 179)" ffffff
    act "hl.dispatch(hl.dsp.window.close({ window = 'title:^Open' }))"
    act "hl.window_rule({ match = { initial_title = '^Secret' }, no_screen_share = true })"
    terminal Secret
    put Secret 300 200
    grim "$shot"
    check "a window kept out of pictures has no name" "$(colour 525 179)" 000000
}

# Opens a window of MGEM's own, with a height, and a terminal with the same name, on a desktop. The outer
# corner of the first is at 60, 100, and that of the other where it is said. The own window has its line inside.
pair() {
    local own=/tmp/own.qml
    cat > "$own" <<QML
//@ pragma AppId mgem-demo
import QtQuick
import Quickshell
import Mgem.Settings
import Mgem.Toolkit
ShellRoot {
    Settings {}
    FrameWindow { title: "$1"; implicitWidth: 502; implicitHeight: $2 }
}
QML
    run "QML_IMPORT_PATH=/usr/share/mgem/qml quickshell --path $own" 2
    terminal "$1"
    act "hl.dispatch(hl.dsp.window.move({ x = 60, y = 100, window = 'class:mgem-demo' }))"
    act "hl.dispatch(hl.dsp.window.move({ x = $(($3 + 1)), y = $(($4 + 29)), window = 'class:kitty' }))"
    act "hl.dispatch(hl.dsp.focus({ workspace = 5 }))"
    act "hl.dispatch(hl.dsp.focus({ workspace = 1 }))"
}
# Takes a picture with each of the two in use, first.png and second.png.
in_turn() {
    act "hl.dispatch(hl.dsp.focus({ window = 'class:mgem-demo' }))"; grim /tmp/first.png
    act "hl.dispatch(hl.dsp.focus({ window = 'class:kitty' }))"; grim /tmp/second.png
}
same() { python3 "$here/frame.py" same "$@"; }

alike() {
    # One of the two names has an even number of letters, the other an odd one.
    pair "${1:-A Quick gyp, 27m}" 347 660 100
    in_turn
    # Both pictures side by side, each window with and without the focus.
    python3 - <<'PY'
import gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf
first, second = (GdkPixbuf.Pixbuf.new_from_file(f"/tmp/{name}.png") for name in ("first", "second"))
for name, own, other in (("focused", first, second), ("other", second, first)):
    both = GdkPixbuf.Pixbuf.new(first.get_colorspace(), first.get_has_alpha(), 8, 502, 720)
    own.copy_area(60, 90, 502, 360, both, 0, 0)
    other.copy_area(660, 90, 502, 360, both, 0, 360)
    both.savev(f"/tmp/{name}.png", "png", [], [])
PY
    cp /tmp/focused.png /tmp/other.png "$here/../.project/tools/check/tmp/" 2> /dev/null
    # The edges of the letters are smoothed a little differently. One pixel to the side is 430
    # for the title in use and 220 for the other.
    check "the title in use is the same" "$(($(same /tmp/focused.png 502 29 0 10 0 370) < 180))" 1
    check "and the other one" "$(($(same /tmp/other.png 502 29 0 10 0 370) < 90))" 1
    check "and the sizer" "$(same /tmp/focused.png 10 10 487 341 487 701)" 0
}

# The pattern beside the name, and the boxes. The letters are for "alike".
titles() {
    local scale="$1" style
    # In a file, since each change of the look has Hyprland read it again. At 2 there is room for the two
    # windows only with one below the other.
    echo "hl.monitor({ output = '', mode = 'preferred', position = 'auto', scale = $scale })" > ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 1
    check "the screen has the scale" "$(hyprctl -j monitors | jq ".[0].scale == $scale")" true
    pair Name 150 60 260
    for style in "${@:2}"; do
        jq -n --arg style "$style" '{shadow: 0, titleStyle: $style}' > "$settings"; sleep 0.8
        in_turn
        for name in first second; do
            cp "/tmp/$name.png" "$here/../.project/tools/check/tmp/title-$style-$scale-$name.png" 2> /dev/null
        done
        check "$style is the same at scale $scale" "$(python3 "$here/frame.py" title /tmp/first.png /tmp/second.png "$scale")" 0
    done
}

# A style in a strip and a grid, one that cannot be read, and none for the window that is not in use.
tiled() {
    terminal One; terminal Two
    mgem mode grid; sleep 0.6
    focus One
    echo '{"shadow": 0, "tiledTitleStyle": "accent"}' > "$settings"; sleep 1.2
    local x y w other
    read -r x y w < <(of One '"\(.at[0]) \(.at[1]) \(.size[0])"' | tr -d '"')
    read -r other _ < <(of Two '"\(.at[0]) \(.at[1])"' | tr -d '"')
    grim "$shot"
    check "a grid has its own style" "$(colour $((x + 20)) $((y - 14)))" 35a152
    check "and the window not in use has none" "$(colour $((other + 20)) $((y - 14)))" ffffff
    # The same for both: what is kept for the one is not to be used for the other.
    act 'hl.config({ plugin = { mgem_frame = { title = "paper ink ink: rise, \\0", tiled_title = "paper ink ink: rise, \\0" } } })'
    focus Two; focus One; grim "$shot"
    check "one that cannot be read is the usual one" "$(colour $((x + 20)) $((y - 14)))" 000000
    mgem mode desktop; sleep 0.6
    put One 300 200; focus One; grim "$shot"
    check "also on a desktop, where it is another" "$(colour 330 175) $(colour 330 179)" "ffffff 000000"
    # The boxes on a title filled with ink: the full box, and the paper beside its mark, let go and held.
    echo '{"shadow": 0, "titleStyle": "ink"}' > "$settings"; sleep 1.2
    grim "$shot"
    check "the full box can be seen on a filled title" "$(colour 786 181) $(colour 778 190)" "ffffff 000000"
    point 786 186; outer_hold 0 0 900 & sleep 0.6; grim "$shot"; wait $!
    check "and is turned round while it is held" "$(colour 786 181) $(colour 778 190)" "000000 ffffff"
    mgem mode grid; sleep 0.6; focus One
    # A look from before there were styles, as after an update until mgem-shell has written it.
    sed -i '/title_style/d' ~/.local/state/mgem/hyprland-look.lua
    hyprctl reload config-only > /dev/null; sleep 0.8; grim "$shot"
    check "and so it is without any" "$(colour $((x + 20)) $((y - 14)))" 000000
    mgem mode desktop; sleep 0.6
    put One 300 200; focus One; grim "$shot"
    check "a desktop has the usual one of its own" "$(colour 330 175) $(colour 330 179)" "ffffff 000000"
}

reload() {
    terminal Terminal
    put Terminal 300 200
    mgem dark; sleep 1.5
    grim "$shot"
    check "the frame follows dark mode" "$(($(printf %d 0x"$(colour 330 175)") < 0x808080))" 1
    mgem light; sleep 1.5
    jq -n '{shadow: 0, fontSize: 20}' > "$settings"; sleep 1.5
    check "and the size of the font" "$(title Terminal)" 34
    hyprctl plugin unload "$plugin" > /dev/null; sleep 1
    check "without the plugin there is no title" "$(title Terminal)" 0
    check "and Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
    hyprctl plugin load "$plugin" > /dev/null; sleep 1.5
    check "with it there is one again" "$(title Terminal)" 34
    # Closed while the plugin draws and moves them.
    for name in One Two Three; do terminal "$name" & done; wait
    act 'for _, window in ipairs(hl.get_windows()) do hl.dispatch(hl.dsp.window.close({ window = window })) end'; sleep 1
    check "many windows that go at once" "$(hyprctl -j clients | jq length)" 0
}

# The menu bar and the title are 28 high here, with a line around the window. The edge below takes 17.
tall() {
    open gtk4 High "1200 700"
    check "a high window has its title under the bar's edge, and fits" "$(of High '[.at, .size]')" "[[40,57],[1200,645]]"
    open gtk4 Larger "1500 900"
    check "so does one larger than the screen" "$(of Larger '[.at, .size]')" "[[1,57],[1278,645]]"
    grim "$here/../.project/tools/check/tmp/tall.png" 2> /dev/null
    open gtk4 Lower "900 640"
    check "one that fits is only moved" "$(of Lower '[.at, .size]')" "[[190,57],[900,640]]"
    open gtk3 X11 "1200 700" GDK_BACKEND=x11
    check "a program of X11" "$(of X11 '[.at, .size]')" "[[40,57],[1200,645]]"
    open gtk4 Small "500 300"
    check "a small one stays in the middle" "$(of Small '[.at, .size]')" "[[390,224],[500,300]]"
    act "mgem.set('grid', 2)"; act "hl.dispatch(hl.dsp.focus({ workspace = 2 }))"
    open gtk4 Tile "1200 700"
    check "in a grid nothing is moved" "$(of Tile .floating)" false
}

case "${1:-}" in
    mouse | modes | tall | programs | gliff | x11 | covered | alike | titles | tiled | reload) "$@" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
