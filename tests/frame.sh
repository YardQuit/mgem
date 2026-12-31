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
#   frame.sh stack      the title that the windows of a stack share, and what a press on it does
#   frame.sh stacks SCALE   its parts at another scale, and many windows in it
#   frame.sh ruler      a stack without title bars
#   frame.sh colours    colours of one's own for the title of a stack and its lines
#   frame.sh guests     windows with a title of their own in a stack
#   frame.sh names      a name that changes behind the window in front, and one that is kept out of pictures
#   frame.sh restless   windows that close, move and change their name while a stack is drawn and pressed
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
here="$(cd "$(dirname "$0")" && pwd)"
plugin=/usr/lib64/mgem/mgem-frame.so
shot=/tmp/frame.png
settings=~/.config/mgem/settings.json
# Hyprland's notices would cover the titles.
hyprctl dismissnotify > /dev/null
# Without a shadow the desk has one colour up to the windows, and those not in use have their own without dimming.
echo '{"shadow": 0, "dimOthers": 0}' > "$settings"; sleep 1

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
put() { act "hl.dispatch(hl.dsp.window.move({ x = $2, y = $3, window = 'title:^$1.*' }))"; }
focus() { act "hl.dispatch(hl.dsp.focus({ window = 'title:^$1.*' }))"; }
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
    check "with paper in the title" "$(colour 330 175)" fafafa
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
    check "its window has one" "$(colour $((x + w / 2)) $((y + h + 8)))" fafafa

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
    check "a name covers the lines" "$(colour 525 179)" fafafa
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
        jq -n --arg style "$style" '{shadow: 0, dimOthers: 0, titleStyle: $style}' > "$settings"; sleep 0.8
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
    echo '{"shadow": 0, "dimOthers": 0, "tiledTitleStyle": "accent"}' > "$settings"; sleep 1.2
    local x y w other
    read -r x y w < <(of One '"\(.at[0]) \(.at[1]) \(.size[0])"' | tr -d '"')
    read -r other _ < <(of Two '"\(.at[0]) \(.at[1])"' | tr -d '"')
    grim "$shot"
    check "a grid has its own style" "$(colour $((x + 20)) $((y - 14)))" 35a152
    check "and the window not in use has none" "$(colour $((other + 20)) $((y - 14)))" fafafa
    # The same for both: what is kept for the one is not to be used for the other.
    act 'hl.config({ plugin = { mgem_frame = { title = "paper ink ink: rise, \\0", tiled_title = "paper ink ink: rise, \\0" } } })'
    focus Two; focus One; grim "$shot"
    check "one that cannot be read is the usual one" "$(colour $((x + 20)) $((y - 14)))" 000000
    mgem mode desktop; sleep 0.6
    put One 300 200; focus One; grim "$shot"
    check "also on a desktop, where it is another" "$(colour 330 175) $(colour 330 179)" "fafafa 000000"
    # The boxes on a title filled with ink: the full box, and the paper beside its mark, let go and held.
    echo '{"shadow": 0, "dimOthers": 0, "titleStyle": "ink"}' > "$settings"; sleep 1.2
    grim "$shot"
    check "the full box can be seen on a filled title" "$(colour 786 181) $(colour 778 190)" "fafafa 000000"
    point 786 186; outer_hold 0 0 900 & sleep 0.6; grim "$shot"; wait $!
    check "and is turned round while it is held" "$(colour 786 181) $(colour 778 190)" "000000 fafafa"
    mgem mode grid; sleep 0.6; focus One
    # A look from before there were styles, as after an update until mgem-shell has written it.
    sed -i '/title_style/d' ~/.local/state/mgem/hyprland-look.lua
    hyprctl reload config-only > /dev/null; sleep 0.8; grim "$shot"
    check "and so it is without any" "$(colour $((x + 20)) $((y - 14)))" 000000
    mgem mode desktop; sleep 0.6
    put One 300 200; focus One; grim "$shot"
    check "a desktop has the usual one of its own" "$(colour 330 175) $(colour 330 179)" "fafafa 000000"
}

reload() {
    terminal Terminal
    put Terminal 300 200
    mgem dark; sleep 1.5
    grim "$shot"
    check "the frame follows dark mode" "$(($(printf %d 0x"$(colour 330 175)") < 0x808080))" 1
    mgem light; sleep 1.5
    jq -n '{shadow: 0, dimOthers: 0, fontSize: 20}' > "$settings"; sleep 1.5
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

# Puts the windows with these titles in one stack, in that order, with the last in front.
stacked() {
    focus "$1"; act "mgem.stacks.toggle()"
    act "local group = hl.get_window('title:^$1.*').group
        for _, title in ipairs({ $(printf "'%s', " "${@:2}") }) do group:add(hl.get_window('title:^' .. title .. '.*'), group.size + 1) end
        hl.dispatch(hl.dsp.event('mgem-stacks'))"
    focus "${!#}"
}
front() { hyprctl -j activewindow | jq -r .title; }
colours() { local at found=; for at in "$@"; do found+=" $(colour ${at/,/ })"; done; echo "${found# }"; }

# The three have 472 pixels, so 157 or 158 each: from 300, 457 and 615. The full box begins at 772.
stack() {
    terminal First; terminal Second; terminal Third; terminal Other
    put First 300 200; put Other 850 450
    stacked First Second Third
    check "a stack has one title" "$(title Third) $(front)" "28 Third"
    check "in the place of the first" "$(of Third '[.at, .size]')" "[[300,200],[500,300]]"
    grim "$shot"
    check "a line parts them" "$(colours 456,176 614,176 771,176)" "000000 000000 000000"
    check "only the one in front has the pattern" "$(colours 330,179 487,179 645,179)" "fafafa fafafa 000000"

    point 380 186; click
    check "a press on a part brings its window to the front" "$(front)" First
    grim "$shot"
    check "and the pattern goes there" "$(colours 330,179 487,179 645,179)" "000000 fafafa fafafa"
    focus Other
    grim "$shot"
    check "without the focus none has it" "$(colours 330,179 487,179 645,179)" "fafafa fafafa fafafa"
    point 540 186; click
    check "one press goes to a window behind in another stack" "$(front)" Second

    drag 700 186 740 226
    check "any part moves the stack" "$(near "$(of Third .at)" "[340,240]") $(front)" "true Third"
    put Third 300 200
    drag 792 509 842 549
    check "the sizer changes the size of all" "$(near "$(of First .size)" "[550,340]") $(of First .size)" \
        "true $(of Third .size)"
    act "hl.dispatch(hl.dsp.window.resize({ x = 500, y = 300, window = 'title:^Third' }))"; put Third 300 200
    point 786 186; click
    check "the full box makes the one in front full" "$(of Third .fullscreen)" 1
    read -r x y w < <(of Third '"\(.at[0]) \(.at[1]) \(.size[0])"' | tr -d '"')
    point $((x + 100)) $((y - 14)); click
    check "and it stays full for another" "$(of First .fullscreen) $(front)" "1 First"
    point $((x + w - 14)) $((y - 14)); click
    check "until it is pressed again" "$(of First '[.fullscreen, .at, .size]')" "[0,[300,200],[500,300]]"

    point 471 186; click right
    check "the right button closes nothing" "$(of Second .title) $(front)" '"Second" First'
    drag 471 186 471 300
    check "nor does letting go beside the box" "$(of Second .title)" '"Second"'
    point 471 186; click; sleep 0.5
    check "a close box closes its window alone" "$(of First .title) $(of Second .title) $(of Third .title)" '"First" null "Third"'
    check "and the one in front stays there" "$(front)" First
    point 314 186; click; sleep 0.5
    check "the last is a window again" "$(of Third '[.grouped, .at, .size]')" "[[],[300,200],[500,300]]"
    grim "$shot"
    check "with its own title" "$(title Third) $(colour 456 176)" "28 fafafa"
}

stacks() {
    local scale="$1" x y w px py dx dy
    echo "hl.monitor({ output = '', mode = 'preferred', position = 'auto', scale = $scale })" > ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 1
    check "the screen has the scale" "$(hyprctl -j monitors | jq ".[0].scale == $scale")" true
    # The first move after a change of scale goes astray.
    outer pointer move 5 5
    act "hl.dispatch(hl.dsp.focus({ workspace = 3 }))"
    for name in One Two Three "Four with a long name that has to be cut" Five Six; do terminal "$name"; done
    stacked One Two Three Four Five Six
    for name in Four One Six; do
        focus "$name"; grim "$shot"
        cp "$shot" "$here/../.project/tools/check/tmp/stack-$scale-$name.png" 2> /dev/null
        read -r x y w < <(of "$name" '"\(.at[0]) \(.at[1]) \(.size[0])"' | tr -d '"')
        # The middle of each part, by the numbers of Measures.hpp: that in front may be wider than the others.
        check "each part brings its window, with $name in front" "$(
            for index in 0 1 2 3 4 5; do
                focus "$name"
                # "point" moves by the pixels of the screen, so the way is that much longer.
                IFS=', ' read -r px py < <(hyprctl cursorpos)
                read -r dx dy < <(python3 -c "
front, room = $(case $name in One) echo 0 ;; Four) echo 3 ;; *) echo 5 ;; esac), $w - 28
wide = max(room / 6, min(120, room / 2)); other = (room - wide) / 5
at = $x + $index * other + (wide - other if $index > front else 0) + (wide if $index == front else other) * 0.7
print(round((at - $px) * $scale), round(($y - 14 - $py) * $scale))")
                WAYLAND_DISPLAY=wayland-0 wlrctl pointer move "$dx" "$dy"; WAYLAND_DISPLAY=wayland-0 wlrctl pointer click left; sleep 0.2
                front | cut -d' ' -f1
            done | paste -sd' ')" "One Two Three Four Five Six"
    done
}

ruler() {
    terminal First; terminal Second; terminal Third
    mgem mode strip; sleep 0.6
    stacked First Second Third
    mgem titles; sleep 1.2
    # The frame of the active window is 3 wide, and the strip with the lines 14 high.
    check "without titles a low strip is left" "$(of Third '[.at, .size]')" "[[13,55],[1254,652]]"
    grim "$shot"
    check "with a line for each window" "$(colours 200,48 600,48 1000,48)" "000000 000000 000000"
    check "thick for the one in front" "$(colours 200,46 600,46 1000,46)" "fafafa fafafa 000000"
    point 600 48; click
    check "a press on it brings the window to the front" "$(front)" Second
    grim "$shot"
    check "and it has the thick line" "$(colours 200,46 600,46 1000,46)" "fafafa 000000 fafafa"
    act "hl.dispatch(hl.dsp.window.fullscreen({ mode = 'fullscreen' }))"
    check "a full screen has none" "$(of Second '[.at, .size]')" "[[0,0],[1280,720]]"
    act "hl.dispatch(hl.dsp.window.fullscreen({ mode = 'fullscreen' }))"
    act "mgem.stacks.toggle()"
    check "nor has a window that is in no stack" "$(of First '.at[1]')" 41
    act "mgem.stacks.toggle()"; mgem titles; sleep 1.2
    check "a stack of one has a title again" "$(of Second '.at[1]')" 67
    mgem mode grid; sleep 0.6; act "mgem.stacks.move('left')"
    mgem titles; sleep 1.2; mgem titles; sleep 1.2
    check "and a grid as well" "$(of Second '.at[1]')" 67
}

guests() {
    terminal Terminal
    put Terminal 300 200
    open header4 Header "300 200"
    run mgem-files 2
    local before
    before="$(of Home/ '[.at, .size]')"
    focus Home/; act "mgem.stacks.toggle()"; sleep 0.5
    check "a window of MGEM's own keeps its place as a stack" \
        "$(of Home/ '[.at[0] - 1, .at[1] - 29, .size[0] + 2, .size[1] + 47]')" "$(jq -c flatten <<< "$before")"
    grim "$shot"
    read -r x y < <(of Home/ '"\(.at[0]) \(.at[1])"' | tr -d '"')
    check "and has the shared title and no other" "$(title Home/) $(colour $((x + 100)) $((y + 26)))" "28 fafafa"
    act "mgem.stacks.toggle()"; sleep 0.5
    check "and is itself again after" "$(of Home/ '[.at, .size]') $(title Home/)" "$before 0"
    stacked Terminal Header Home/
    sleep 0.5; grim "$shot"
    cp "$shot" "$here/../.project/tools/check/tmp/stack-guests.png" 2> /dev/null
    check "all three have one title" "$(title Home/) $(of Home/ .at)" "28 [300,200]"
    check "and MGEM's own draws none under it" "$(colours 330,{205..227} | tr ' ' '\n' | sort -u)" fafafa
    focus Header
    check "one with a header bar has it above that" "$(title Header) $(of Header '[.at, .size]')" "28 [[300,200],[500,300]]"
    act "mgem.stacks.move('up')"
    check "and loses it when it leaves" "$(put Header 850 450; title Header)" 0
    focus Home/; act "mgem.stacks.move('up')"; sleep 0.5
    put Home/ 500 80
    check "and so does MGEM's own" "$(title Home/) $(title Terminal)" "0 28"
    mgem mode grid; sleep 0.6
    focus Home/; act "mgem.stacks.toggle()"; sleep 0.5
    check "in a grid too" "$(of Home/ '[.at[1], .size[1]] | add')" 709
    run mgem-control 2
    check "a small program of MGEM's comes to the stack" "$(of "Control Panel" '.grouped | length')" 2
    check "and has the shared title and no other" "$(title "Control Panel")" 28
}

names() {
    # The picture of the first two parts of three, without the lines around them.
    part() { grim -g "$1,174 100x24" - | md5sum; }
    run "kitty --class changes -o confirm_os_window_close=0 -o initial_window_width=500 -o initial_window_height=300 -o remember_window_size=no sh -c 'printf \"\\033]2;First\\007\"; while [ ! -e /tmp/go ]; do sleep 0.1; done; printf \"\\033]2;Changed\\007\"; sleep 100'"
    act "hl.window_rule({ match = { initial_title = '^Secret' }, no_screen_share = true })"
    terminal Secret; terminal Third
    put First 300 200
    stacked First Secret Third
    local first second
    first="$(part 330)" second="$(part 487)"
    grim -g "487,174 100x24" -t ppm /tmp/part.ppm
    check "a window kept out of pictures has no name in a stack" "$(python3 -c "
data = open('/tmp/part.ppm', 'rb').read()[-7200:]
print(len(set(data)))")" 1
    touch /tmp/go; sleep 0.6
    check "the name has changed" "$(of Changed .title)" '"Changed"'
    check "a new name is drawn, though its window is behind" "$([ "$(part 330)" != "$first" ] && echo drawn)" drawn
    check "and the others stay" "$(part 487)" "$second"
}

# Whether some pixel of a part of the screen, "X,Y WxH", is close to a colour.
holds() {
    grim -g "$1" -t ppm - | python3 -c '
import sys
data, colour = sys.stdin.buffer.read(), bytes.fromhex(sys.argv[1])
width, height = map(int, data.split(maxsplit=3)[1:3])
points = data[-width * height * 3:]
close = any(all(abs(a - b) < 40 for a, b in zip(points[at:at + 3], colour)) for at in range(0, len(points), 3))
print("yes" if close else "no")' "$2"
}

own_colours() {
    set_look() { echo "{ \"shadow\": 0, \"dimOthers\": 0$1 }" > "$settings"; sleep 1.2; }
    # The picture of the whole title.
    title_picture() { grim -g "300,172 500x28" - | md5sum; }
    # A place in each part, between its close box and its name, and the names and close marks.
    fills() { grim "$shot"; colours 333,175 490,175 648,175; }
    names() { echo "$(holds "372,178 40x16" "$1") $(holds "529,178 40x16" "$1") $(holds "687,178 40x16" "$1")"; }
    marks() { echo "$(holds "307,179 14x14" "$1") $(holds "464,179 14x14" "$1") $(holds "622,179 14x14" "$1")"; }
    terminal First; terminal Second; terminal Third; terminal Other
    put First 300 200; put Other 850 450
    stacked First Second Third
    local usual look
    usual="$(title_picture)"
    check "the usual look has paper and the pattern" "$(fills) $(colour 648 179)" "fafafa fafafa fafafa 000000"

    set_look ', "stackActive": "#102060", "stackOther": "#f2b705"'
    check "each part has its colour at once" "$(fills)" "f2b705 f2b705 102060"
    check "paper is read on the dark one" "$(names fafafa) / $(marks fafafa)" "no no yes / no no yes"
    check "and ink on the light ones" "$(names 000000) / $(marks 000000)" "yes yes no / yes yes no"
    check "the pattern is drawn as the name" "$(colour 648 179) $(colour 648 181)" "fafafa 102060"
    point 380 186; click
    check "the colour goes with the window in front" "$(fills)" "102060 f2b705 f2b705"
    focus Third; focus Other
    check "out of use the colours stay" "$(fills)" "f2b705 f2b705 102060"
    check "without the pattern" "$(colour 648 179)" 102060
    check "and only the name in front is not faded" "$(names 000000) / $(names fafafa)" "no no no / no no yes"

    focus Third
    set_look ', "stackActive": "#102060"'
    check "one can have a colour alone" "$(fills)" "fafafa fafafa 102060"
    set_look ', "stackOther": "#f2b705"'
    check "and the other" "$(fills) $(colour 648 179)" "f2b705 f2b705 fafafa 000000"
    set_look ', "stackActive": "theme", "stackOther": "theme"'
    check "the theme's is the usual look again" "$(title_picture)" "$usual"

    set_look ', "dark": true, "stackActive": "ink", "stackOther": "#808080"'
    check "in dark mode ink is light" "$(fills)" "808080 808080 dadada"
    check "and the dark paper is read on both" "$(names 080d15)" "yes yes yes"
    check "not the light ink on grey" "$(holds "372,178 40x16" dadada)" no

    # As a settings file of an older version of MGEM leaves it.
    look=~/.local/state/mgem/hyprland-look.lua
    sed -i '/stack_/d' "$look"; hyprctl reload > /dev/null; sleep 1.2
    check "a look without the colours is the theme's" "$(fills) $(hyprctl configerrors | tr -d '\n')" "080d15 080d15 080d15 "

    # Without title bars the lines have the colours.
    set_look ', "stripTitles": false, "stackActive": "#d6336c", "stackOther": "#2f6bff"'
    mgem mode strip; sleep 1
    local x w one two three
    lines() {
        focus "$1"; grim "$shot"
        read -r x w < <(of Third '"\(.at[0]) \(.size[0])"' | tr -d '"')
        one=$((x + w / 6)) two=$((x + w / 2)) three=$((x + w * 5 / 6))
    }
    lines Third
    check "a line has the colour of its window" "$(colours $one,48 $two,48 $three,48)" "2f6bff 2f6bff d6336c"
    check "thick for the one in front" "$(colours $one,46 $two,46 $three,46)" "fafafa fafafa d6336c"
    lines Other
    check "out of use the others are faded" "$(colours $one,48 $two,48 $three,48)" "628ffe 628ffe d6336c"
}

restless() {
    # Each has another name fifty times a second.
    busy() { run "kitty --class busy -o confirm_os_window_close=0 -o initial_window_width=500 -o initial_window_height=300 -o remember_window_size=no sh -c 'while :; do printf \"\\033]2;$1 \$((n += 1))\\007\"; sleep 0.02; done'" 0.6; }
    alive() { hyprctl -j monitors | jq length; }
    local round
    for name in A B C D; do busy "$name"; done
    put A 300 200
    stacked A B C D
    check "names that change are drawn" "$(title D) $(alive)" "28 1"
    # The close box of B is held while B closes, then its part while A, in front of it, goes.
    point 432 186; outer_hold 0 0 1200 & sleep 0.5
    kill -9 "$(of B .pid)"; wait $!
    check "one that closes while its box is held takes no other along" "$(hyprctl -j clients | jq length) $(alive)" "3 1"
    # The stack is dragged while the one in front closes.
    focus D
    point 700 186; outer_hold 60 60 1200 & sleep 0.6
    kill -9 "$(of D .pid)"; wait $!
    check "the one that is dragged closes" "$(hyprctl -j clients | jq length) $(alive)" "2 1"
    # And while it is taken apart.
    focus A; put A 300 200
    point 600 186; outer_hold 60 60 1200 & sleep 0.6
    act "mgem.stacks.toggle()"; wait $!
    check "a stack is taken apart while it is dragged" "$(hyprctl -j clients | jq '[.[].grouped | length] | add') $(alive)" "0 1"
    for name in E F G; do busy "$name"; done
    stacked A C E F G
    for round in $(seq 12); do
        hyprctl eval "local all = hl.get_windows(); local side = ({ 'left', 'right', 'up', 'down' })[$round % 4 + 1]
            hl.dispatch(hl.dsp.focus({ window = all[$round % #all + 1] }))
            mgem.stacks.move(side) mgem.stacks.turn(true) mgem.stacks.move(side)
            if $round % 5 == 0 then mgem.stacks.toggle() end
            if $round == 6 then mgem.set('grid') elseif $round == 9 then mgem.set('strip') end" > /dev/null
        sleep 0.1
    done
    check "moved about without rest" "$(hyprctl -j clients | jq length) $(alive)" "5 1"
    hyprctl plugin unload "$plugin" > /dev/null; sleep 0.5; hyprctl plugin load "$plugin" > /dev/null; sleep 0.8
    check "the plugin comes out and in meanwhile" "$(alive)" 1
    hyprctl -j clients | jq '.[].pid' | xargs kill -9; sleep 1
    check "and all go at once" "$(hyprctl -j clients | jq length) $(alive)" "0 1"
}

case "${1:-}" in
    colours) own_colours ;;
    stack | stacks | ruler | guests | names | restless | mouse | modes | tall | programs | gliff | x11 | covered | alike | titles | tiled | reload) "$@" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
