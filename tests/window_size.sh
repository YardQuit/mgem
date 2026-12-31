#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that a window gets an exact size in pixels, by the size of the pictures that are taken of
# it. Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives it "point",
# "click" and "type". The parts do not depend on each other and can run in sessions side by side:
#   window_size.sh scale 1|1.25|1.5|1.6|2   what a picture of the window and one of the screen have, on a large screen
#   window_size.sh programs   programs with a least, a largest or one size, with steps, and with a frame of their own
#   window_size.sh command    "mgem size" and what it says
#   window_size.sh box        the box: what is typed, chosen, kept and put back
#   window_size.sh back       where a window goes back to, in each mode
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
saved=~/.config/mgem/settings.json

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.5}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.4}"; }
open() { for title in "$@"; do act "exec_cmd('kitty --title $title')" 0.9; done; }
to() { act "focus({ window = 'title:^$1\$' })" 0.2; }
of() { hyprctl -j clients | jq -c --arg name "$1" "[.[] | select(.title == \$name or .class == \$name)][0] | $2"; }
place() { of "$1" '.at + .size | map(tostring) | join(" ")' | tr -d '"'; }
size() { of "$1" '.size | map(tostring) | join("x")' | tr -d '"'; }

# A window of one colour, magenta, with the title and the frame that are asked for.
cat > /tmp/window.py <<'PY'
import sys, gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk
kind = sys.argv[1]
window = Gtk.Window(title=kind)
hints, geometry = Gdk.WindowHints, Gdk.Geometry()
if kind == "own":
    window.set_titlebar(Gtk.HeaderBar(title=kind, show_close_button=True))
elif kind == "limits":
    geometry.min_width, geometry.min_height, geometry.max_width, geometry.max_height = 300, 200, 600, 400
    window.set_geometry_hints(None, geometry, hints.MIN_SIZE | hints.MAX_SIZE)
elif kind == "steps":
    geometry.min_width = geometry.min_height = geometry.width_inc = geometry.height_inc = 50
    window.set_geometry_hints(None, geometry, hints.MIN_SIZE | hints.BASE_SIZE | hints.RESIZE_INC)
elif kind == "fixed":
    window.set_resizable(False)
    window.set_size_request(400, 300)
window.set_default_size(500, 300)
style = Gtk.CssProvider()
style.load_from_data(b"window, .background { background: #ff00ff; }")
Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), style, 900)
window.connect("destroy", Gtk.main_quit)
window.show_all()
Gtk.main()
PY

# What a recorder of windows gets: width and height of the picture of one.
recorded() { timeout 5 grim -T "$(of "$1" .stableId | tr -d '"')" -t ppm - | head -c 20 | sed -n 2p | tr ' ' x; }

# The place of the window in a picture of the whole screen, in pixels: "left top width height" of what is magenta, or
# with "frame" of all that is neither that nor the desk.
seen() {
    timeout 5 grim -s "$scale" -o BIG -t ppm - | python3 -c '
import sys
data = sys.stdin.buffer.read()
width, height = map(int, data.split(maxsplit=3)[1:3])
points = memoryview(data)[-width * height * 3:]
def at(x, y): return tuple(points[(y * width + x) * 3:][:3])
def inside(x, y):
    red, green, blue = at(x, y)
    return red > 200 and green < 60 and blue > 200
middle_x, middle_y = width // 2, height // 2
left, right = middle_x, middle_x
while left > 0 and inside(left - 1, middle_y): left -= 1
while right < width - 1 and inside(right + 1, middle_y): right += 1
top, bottom = middle_y, middle_y
while top > 0 and inside(middle_x, top - 1): top -= 1
while bottom < height - 1 and inside(middle_x, bottom + 1): bottom += 1
if sys.argv[1] == "frame":
    # The line is black, and beside it is the shadow on the desk, which is green.
    def dark(x, y): return sum(at(x, y)) < 60
    while left > 0 and dark(left - 1, middle_y): left -= 1
    while right < width - 1 and dark(right + 1, middle_y): right += 1
    # A place where the title and the edge have nothing but paper and lines.
    x = left + 60 * (right - left) // 100
    def green(x, y): return at(x, y)[1] > at(x, y)[0] + 25
    while top > 0 and not green(x, top - 1): top -= 1
    while bottom < height - 1 and not green(x, bottom + 1): bottom += 1
print(left, top, right - left + 1, bottom - top + 1)' "$1"
}

scale() {
    scale=$1
    hyprctl output create headless BIG > /dev/null; sleep 1
    # In the file, since the settings that are written below make Hyprland read it again.
    echo "hl.monitor({ output = 'BIG', mode = '4800x2880@60', position = '1280x0', scale = $scale })" >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 1.5
    check "the screen has the scale" "$(hyprctl -j monitors | jq -c '.[] | select(.name == "BIG") | [.width, .scale * 100 | round]')" \
        "[4800,$(jq -n "$scale * 100 | round")]"
    act 'focus({ monitor = "BIG" })'
    # Without a shadow the frame ends where the desk begins, and dark so that nothing else is black.
    lua 'mgem.set("strip")'; echo '{ "shadow": 0, "wallpaper": "" }' > "$saved"; sleep 1.5
    act "exec_cmd('kitty --title plain -o background=#ff00ff -o cursor=#ff00ff sleep 600')" 1.5
    to plain
    local wished got
    for wished in 1920x1080 1280x720 1080x1920; do
        got="$(mgem size "$wished")"
        check "$wished at $scale is said" "$got" "$wished"
        check "a picture of the window has just that" "$(recorded plain)" "$wished"
        check "and so has the window on the screen" "$(seen contents | cut -d' ' -f3- | tr ' ' x)" "$wished"
        got="$(mgem size "$wished" --frame)"
        check "$wished at $scale with its frame is said" "$got" "$wished"
        check "and is seen on the screen" "$(seen frame | cut -d' ' -f3- | tr ' ' x)" "$wished"
    done
    # A window begins where a pixel does, also after it was moved by hand.
    act "window.move({ x = 1487, y = 133, window = 'title:^plain\$' })"; mgem size 1280x720 > /dev/null
    check "it begins with a whole pixel" "$(of plain ".at | map((. - 0) * $scale) | [.[0] - 1280 * $scale, .[1]] | map((. - round) | fabs < 0.01) | all")" true
    # Every size within a stretch is met, or the nearest is said.
    local missed=0 wrong=0 wide nearest
    for wide in $(seq 1001 1012); do
        got="$(mgem size "${wide}x701" 2>&1)"
        nearest="$(recorded plain)"
        [ "$got" = "${wide}x701" ] && [ "$nearest" = "$got" ] && continue
        missed=$((missed + 1))
        [ "$got" = "mgem: At a scale of $scale no window is $wide x 701. The nearest is ${nearest/x/ x }, which it is now." ] \
            && [ $((${nearest%x*} - wide)) -ge -1 ] && [ $((${nearest%x*} - wide)) -le 1 ] || { wrong=$((wrong + 1)); echo "$wide: $got, $nearest"; }
    done
    echo "$missed of 12 sizes cannot be met at $scale"
    check "a size that the scale cannot give is said with the nearest" "$wrong" 0
    # With the frame each edge comes to the nearest pixel by itself.
    wrong=0
    # One that is laid out comes to the middle of the screen, where it is looked for.
    lua "mgem.float(hl.get_window('title:^plain\$'), false)"
    for wide in $(seq 1001 1006); do
        got="$(mgem size "${wide}x$((wide - 300))" --frame 2>&1 | sed 's/.*The nearest is \([0-9]*\) x \([0-9]*\),.*/\1x\2/')"
        nearest="$(seen frame | cut -d' ' -f3- | tr ' ' x)"
        [ "$got" = "$nearest" ] && [ $((${got%x*} - wide)) -ge -1 ] && [ $((${got%x*} - wide)) -le 1 ] \
            || { wrong=$((wrong + 1)); echo "$wide with its frame: $got, $nearest"; }
    done
    check "what is said of one with its frame is what is seen" "$wrong" 0
}

programs() {
    act 'focus({ workspace = 2 })'
    local kind
    for kind in limits steps own fixed; do act "exec_cmd('python3 /tmp/window.py $kind')" 1.3; done
    to limits
    check "more than the largest" "$(mgem size 800x500 2>&1)" "mgem: The program does not take 800 x 500. The window is 600 x 400 now."
    check "a picture has what was said" "$(recorded limits)" 600x400
    check "less than the least" "$(mgem size 200x150 2>&1)" "mgem: The program does not take 200 x 150. The window is 300 x 200 now."
    check "one within" "$(mgem size 501x333)" 501x333
    to steps
    check "steps are not kept to by a program of Wayland" "$(mgem size 777x433) $(recorded steps)" "777x433 777x433"
    act "window.close({ window = 'title:^steps\$' })"
    act "exec_cmd('env GDK_BACKEND=x11 python3 /tmp/window.py steps')" 1.5; to steps
    # Hyprland keeps to the steps of X11 or not. What is said is to be what a picture has.
    local said; said="$(mgem size 777x433 2>&1)"
    [ "$said" = 777x433 ] || said="$(sed 's/.*The window is \([0-9]*\) x \([0-9]*\) now.*/\1x\2/' <<< "$said")"
    check "one of X11 with steps has what is said" "$(of steps .xwayland) $(recorded steps)" "true $said"
    to fixed
    check "one that has one size keeps it" "$(mgem size 800x500 2>&1)" "mgem: The program does not take 800 x 500. The window is 400 x 300 now."
    to own
    check "a program with a frame of its own" "$(mgem size 700x500) $(recorded own)" "700x500 700x500"
    check "has it inside, and only a line around it" "$(mgem size 700x500 --frame) $(recorded own)" "700x500 698x498"
    local program
    for program in mgem-files mgem-network mgem-control; do
        act "exec_cmd('$program')" 3.5; act "focus({ window = 'class:$program' })"
        # The Control Panel is not made narrower than its widest page.
        check "$program at once" "$(mgem size 1111x633 --frame) $(recorded "$program")" "1111x633 1111x633"
        check "and again" "$(mgem size 1201x655) $(recorded "$program")" "1201x655 1201x655"
    done
}

command() {
    act 'focus({ workspace = 3 })'
    check "it has no usual key" "$(hyprctl -j binds | jq '[.[] | select(.description == "mgem: window_size")] | length')" 0
    check "with no window in use" "$(mgem size 800x500 2>&1)" "mgem: There is no window in use that can be given a size."
    open a b; to b
    local wrong
    for wrong in 800 800x 99x500 800x9000 800.5x500 -5x500 '800x500)' ''; do
        check "\"$wrong\" is no size" "$(mgem size "$wrong" 2>&1)" "mgem: A size is two whole numbers from 100 to 8192, such as 1920x1080."
    done
    check "nothing has happened by that" "$(of b .floating)" false
    check "nor by a word that it does not know" "$(mgem size 800x500 --all > /dev/null 2>&1; echo $?), $(of b .floating)" "2, false"
    check "a size" "$(mgem size 800x500; echo $?)" "800x500"$'\n'0
    check "the window floats, in the middle of the room" "$(place b), $(of a '.size[0]')" "240 129 800 500, 1258"
    check "one with its frame" "$(mgem size 800x500 --frame), $(size b)" "800x500, 798x453"
    check "larger than the screen it is given all the same" "$(mgem size 1920x1080 2> /tmp/said; echo $?), $(size b)" "1920x1080"$'\n'"0, 1920x1080"
    check "and that is said" "$(cat /tmp/said)" "mgem: The screen has room for 1280 x 645, so a part of it is not seen. In a recording of the window it is black there."
    check "its title can be reached" "$(place b)" "0 57 1920 1080"
    check "nothing is kept of it for the box" "$(jq -c .windowSizes "$saved" 2> /dev/null)" ""
    act 'window.fullscreen({ mode = "maximized" })' 0.8
    check "one that fills the screen gets it too" "$(mgem size 640x480), $(of b .fullscreen) $(size b)" "640x480, 0 640x480"
}

box() {
    act 'focus({ workspace = 3 })'
    open a b; to b
    picture() { grim "/mgem/.project/tools/check/tmp-size-$1.png" 2> /dev/null; }
    # The box is in the middle of the screen, 420 wide. Its buttons are pressed by their places.
    at() { local x y; read -r x y _ < <(place "Window size"); point $((x + $1)) $((y + $2)); click; sleep "${3:-0.4}"; }
    mgem size; sleep 1
    check "the box opens, and the window stays where it is" "$(of "Window size" .floating) $(of b .floating)" "true false"
    picture box
    type 801 -k Tab 501 -k Return; sleep 1
    check "what is typed is given" "$(size b), $(of b .floating)" "801x501, true"
    check "and kept" "$(jq -c '[.windowSizes, .sizeFramed]' "$saved")" '[[{"name":"801x501"}],false]'
    picture given
    check "the box is in front, with the keyboard" "$(hyprctl -j activewindow | jq -r .title)" "Window size"
    mgem size; sleep 0.5
    check "asked for again it stays with its window" "$(hyprctl -j clients | jq '[.[] | select(.title == "Window size")] | length')" 1
    at 200 134; type -k Return; sleep 1
    check "a usual size is chosen" "$(size b), $(jq -c '.windowSizes | length' "$saved")" "1280x720, 1"
    at 60 134; at 160 216; type -M ctrl a -m ctrl; at 60 90; type -M ctrl a -m ctrl; type 700 -k Tab 500 -k Return; sleep 1
    check "with the frame" "$(size b), $(jq -c '[(.windowSizes | map(.name)), .sizeFramed]' "$saved")" '698x453, [["801x501","700x500"],true]'
    picture framed
    before="$(size b)"
    type -k Tab -M shift -k Tab -m shift; type -M ctrl a -m ctrl; type 9999 -k Return; sleep 0.8
    check "one that cannot be is not given" "$(size b)" "$before"
    picture wrong
    at 60 366 1
    check "\"Put back\" lays the window out again" "$(of b .floating)" false
    type -k Escape; sleep 0.4
    check "Escape closes the box" "$(of "Window size" .title)" null
    to a; mgem size; sleep 0.8
    act "window.close({ window = 'title:^a\$' })"; type 640 -k Tab 480 -k Return; sleep 1
    check "with the window gone, nobody gets the size" "$(size b)" "1258x642"
    picture gone
    act "window.close({ window = 'title:^Window size\$' })"; sleep 0.4
    to b; mgem size; sleep 1
    check "it opens anew, with the last choice" "$(of "Window size" .title)" '"Window size"'
    type 640 -k Tab 480 -k Return; sleep 1
    check "which is with the frame" "$(size b)" 638x433
    # Another row of sizes has come above the choice.
    at 60 252; at 60 90; type -M ctrl a -m ctrl; type 640 -k Tab 480 -k Return; sleep 1
    check "and the same numbers for the content make it larger" "$(size b)" 640x480
    type -k Escape; sleep 0.4
    # A window of MGEM's draws its title bar itself, and there is no frame to choose.
    lua "hl.exec_cmd('mgem-programs')" 2; act "focus({ window = 'class:^mgem-programs\$' })"; mgem size; sleep 1; picture own
    at 160 252; at 60 90; type -M ctrl a -m ctrl; type 900 -k Tab 500 -k Return; sleep 1
    check "one of MGEM's own is as large as said" "$(size mgem-programs)" 900x500
    check "and the last choice of a frame is kept" "$(jq .sizeFramed "$saved")" false
}

back() {
    back_of() { lua "mgem.sizes.back('title:^$1\$')" 0.8; }
    act 'focus({ workspace = 2 })'; echo '{"stripWindows": 3}' > "$saved"; sleep 1.3
    row() { hyprctl -j clients | jq -r '[.[] | select(.workspace.name == "2")] | sort_by(.at) | map(select(.floating | not).title) | join(" ")'; }
    open a b c; to b
    mgem size 700x400 > /dev/null; mgem size 600x400 > /dev/null
    check "the others close up" "$(row)" "a c"
    back_of b
    check "from a strip it goes back between the others" "$(row)" "a b c"
    type -M logo -k g -m logo; sleep 0.5; act 'window.resize({ x = 500, y = 300 })'; act 'window.move({ x = 200, y = 100 })'
    mgem size 700x400 > /dev/null; back_of b
    check "one that floated goes back to its place" "$(place b), $(of b .floating)" "200 100 500 300, true"
    back_of b
    check "a second time nothing happens" "$(place b), $(of b .floating)" "200 100 500 300, true"
    type -M logo -k g -m logo; sleep 0.5; mgem size 700x400 > /dev/null; mgem mode desktop; sleep 0.8
    check "the size stays when the mode changes" "$(size b)" 700x400
    back_of b
    check "on a desktop it goes back to its place there" "$(place b), $(of b .floating)" "200 100 500 300, true"
    mgem mode strip; sleep 0.8
    check "and is laid out again in the next strip" "$(of b .floating) $(of b '.tags | index("mgem-floated")')" "false null"
    # Laid out by hand and floated again, it has a place of its own, which is the one to go back to.
    mgem size 600x400 > /dev/null; type -M logo -k g -m logo; sleep 0.6; type -M logo -k g -m logo; sleep 0.6
    can_go_back() { hyprctl repl "return mgem.sizes.of('title:^$1\$')" | grep -o '"back": [a-z]*'; }
    check "laid out in between, there is nothing to put back" "$(can_go_back b)" '"back": false'
    act 'window.resize({ x = 450, y = 350 })'; act 'window.move({ x = 400, y = 300 })'
    mgem size 700x450 > /dev/null; back_of b
    check "and it goes back to where it was put since" "$(place b), $(of b .floating)" "400 300 450 350, true"
}

case "${1:-}" in
    scale | programs | command | box | back) "$@" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
