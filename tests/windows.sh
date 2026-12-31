#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the list of the open windows in a real MGEM session, with a mouse and a keyboard. Runs inside a session on a
# screen of 1280 x 720 at scale 1, started by "dev session", which gives it "point", "click" and "type". The parts do
# not depend on each other and can run in sessions side by side:
#   windows.sh list      the sign in the menu bar and its menu: choosing, closing, the order
#   windows.sh titles    titles that are empty, long, markup or turned round, and that none is written down
#   windows.sh many      more windows than the screen has room for in a menu
#   windows.sh screens   windows on two screens
#   windows.sh step      stepping through the windows with Super+Tab
#   windows.sh keys      the same with other keys, with an mgem-shell that hangs, and on a locked screen
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# The keyboard of "type" has its keys in other places than a real one. The sign stands right after the menus.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
look() {
    echo "{\"barHidden\": \"notices,workspaces,background,vpn,layout,volume,battery,awake\",
        \"barParts\": [{\"name\": \"windows\", \"zone\": \"left\"}]${1:-}}" > ~/.config/mgem/settings.json; sleep 1.2
}
look; hyprctl reload > /dev/null; sleep 0.5; hyprctl dismissnotify > /dev/null
SIGN=185
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.4}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.4}"; }
# Opens terminals that write down what is typed in them, up to Return, in a file with their title.
open() { for title in "$@"; do act "exec_cmd([[kitty -o confirm_os_window_close=0 --title $title sh -c 'while read -r a; do echo \$a > /tmp/typed-$title; done']])" 0.9; done; }
used() { hyprctl -j activewindow | jq -r '"\(.title) on \(.workspace.name)"'; }
# Types into whatever has the keyboard and prints which of the terminals got it.
typing() {
    rm -f /tmp/typed-*; type "x"; type -k Return; sleep 0.2
    find /tmp -maxdepth 1 -name 'typed-*' | sed 's/.*typed-//'
}
picture() { grim "/mgem/.project/tools/check/tmp-windows-$1.png"; }
# Clicks the sign, and with a number the line of the menu at that place, the first being 0.
sign() { point "$SIGN" 14; click; sleep 0.3; }
line() { point "$((SIGN + 40))" $((46 + 26 * $1)); click; sleep 0.4; }
# Whether a menu hangs from the sign.
shown() {
    [ "$(hyprctl -j layers | jq '[.. | objects | select(.namespace? == "mgem-sheet")] | length')" -gt 0 ] && echo yes || echo no
}

list() {
    sign; picture none
    check "without a window it opens too" "$(shown)" yes
    line 0
    check "and says so, which cannot be chosen" "$(shown)" yes
    type -k Escape
    check "Escape closes it" "$(shown)" no
    open a b
    act 'focus({ workspace = 2 })'
    open c d
    act 'focus({ workspace = 1 })'
    check "b was used last there" "$(used)" "b on 1"
    # Workspace 1, b, a, Workspace 2, d, c.
    sign; picture list
    check "the menu opens" "$(shown)" yes
    sign
    check "a click on the sign closes it" "$(shown)" no
    sign; line 0
    check "a heading cannot be chosen" "$(shown)" yes
    line 2
    check "a window on this workspace is chosen" "$(used) $(shown)" "a on 1 no"
    check "and has the keyboard" "$(typing)" a
    sign; line 5
    check "one on another workspace shows that" "$(used)" "c on 2"
    check "and has the keyboard there" "$(typing)" c
    # Now Workspace 1, a, b, Workspace 2, c, d.
    sign; type -k Down -k Down -k Return; sleep 0.4
    check "the keyboard chooses, and what was used last is first" "$(used)" "b on 1"
    check "with the keyboard" "$(typing)" b
    act 'focus({ workspace = 5 })'
    sign; line 1
    check "from an empty workspace too" "$(used) $(typing)" "b on 1 b"
    # The desktop has the keyboard, while Hyprland still calls b the one in use.
    point 1200 650; click; sleep 0.3
    check "the desktop has the keyboard" "$(typing)" ""
    sign; line 1
    check "a window gets it back from the desktop" "$(used) $(typing)" "b on 1 b"
    sign
    lua "hl.dispatch(hl.dsp.window.close({ window = 'title:^a\$' }))" 0.6
    picture closed
    line 2
    check "a window that has closed meanwhile cannot be chosen" "$(shown) $(used)" "yes b on 1"
    type -k Escape
    # Workspace 2 has c and d in a stack, with c in front, and then d alone in the front of it.
    act 'focus({ workspace = 2 })'; lua 'mgem.stacks.move("right")'
    check "c and d are a stack" "$(hyprctl -j activewindow | jq -c '[.title, (.grouped | length)]')" '["c",2]'
    act 'focus({ workspace = 1 })'
    sign; line 4
    check "a window in a stack comes to its front" \
        "$(used) $(hyprctl -j clients | jq -r '.[] | select(.title == "d") | .visible') $(typing)" "d on 2 true d"
    # Two on a desktop, of which one fills the screen.
    act 'focus({ workspace = 1 })'; open e; lua 'mgem.fullscreen.whole()'
    lua 'mgem.switching.go(hl.get_window("title:^b$").address)'
    check "a window comes over one that fills the screen" "$(used) $(typing)" "b on 1 b"
    lua 'mgem.switching.go("0x1234")'; lua 'mgem.switching.go("nothing")'
    check "an address that no window has does nothing" "$(used)" "b on 1"
}

# Opens windows of one program, one for each line of a file, with that line as the title. "\\n" stands for a new line.
cat > /tmp/titled.py <<'PY'
import sys, gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib
def show(title):
    window = Gtk.Window(title=title.replace("\\n", "\n"))
    window.set_default_size(300, 200)
    window.connect("key-press-event", lambda *_: open("/tmp/typed-" + str(titles.index(title)), "w").close())
    window.show_all()
titles = open(sys.argv[1], encoding="utf-8").read().split("\n")[:-1]
for place, title in enumerate(titles):
    GLib.timeout_add(60 * place, show, title)
Gtk.main()
PY
titled() { act "exec_cmd('env GDK_BACKEND=${2:-wayland} python3 -I /tmp/titled.py $1')" "${3:-3}"; }

titles() {
    # Nothing, markup, one that turns the text round, a long one, wide letters, letters with many marks, lines.
    python3 -I -c '
import sys
print("", "<b>bold</b> <img src=\"file:///etc/passwd\"> &amp;", "letter\u202efdp.exe", "long " * 700, "\ufdfd" * 200,
    "\u6f22\u5b57" * 100, "z" + "\u0335\u0321\u0322\u0327\u0328\u0301\u0300\u0302" * 12, "two\\nlines", "secret-9f3b7c",
    sep="\n")' > /tmp/titles
    titled /tmp/titles
    check "all are open" "$(hyprctl -j clients | jq length)" 9
    # Workspace 1, then the last that was opened first.
    sign; picture titles
    check "the menu is no wider than it may be" "$(paper 700 60) $(paper 780 60)" "yes no"
    line 9; sleep 0.3
    check "the one without a title is chosen" "$(hyprctl -j activewindow | jq -c .title) $(typing)" '"" 0'
    sign; line 5; sleep 0.3
    check "and one that is far too wide" "$(typing)" 5
    # Each of MGEM's programs is told of every window by Hyprland.
    act "exec_cmd('mgem-files')" 1.5
    check "no title is written down" "$(written secret-9f3b7c)" ""
    check "no program is started with logs of all it hears" \
        "$(grep -lE '^(exec |setsid | )*quickshell --path' /mgem/bin/*)" ""
    check "though this test would find one" "$(echo secret-9f3b7c > ~/.cache/found; written secret-9f3b7c)" "$HOME/.cache/found"
}
# Whether the paper of a menu is at this place.
paper() {
    grim -g "$1,$2 1x1" -t ppm - | tail -c 3 | od -An -tu1 | { read -r r g b; [ "$r$g$b" = 250250250 ] && echo yes || echo no; }
}
# Prints the files of MGEM and of its programs that have a text in them, as letters of one byte or of two.
written() {
    mkdir -p ~/.cache
    find "$XDG_RUNTIME_DIR" ~/.cache ~/.config ~/.local /tmp -type f ! -name titles 2> /dev/null |
        python3 -I -c '
import sys
for name in sys.stdin.read().splitlines():
    try:
        data = open(name, "rb").read()
    except OSError:
        continue
    if any(sys.argv[1].encode(code) in data for code in ("utf-8", "utf-16-le")): print(name)' "$1"
}

many() {
    seq 1 70 > /tmp/titles
    titled /tmp/titles wayland 9
    check "all are open" "$(hyprctl -j clients | jq length)" 70
    sign; picture many
    type -k End; sleep 0.3; picture many-end
    check "the menu goes to the lower edge of the screen" "$(paper 300 713)" yes
    # Only 64 are told in their order, the others come after them.
    type -k Return; sleep 0.5
    check "the last line of a long menu can be chosen" "$(typing | grep -c .)" 1
    sign; line 2
    check "and the first ones" "$(typing | grep -c .)" 1
    tab -7 1500 & sleep 1.6
    check "many are shown to step through" "$(stepper)" 1
    picture many-step
    wait $!
    # A menu of an X11 program is a window to Hyprland, and none in the list.
    cat > /tmp/menu.py <<'PY'
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib
window, menu = Gtk.Window(title="x11"), Gtk.Menu()
menu.append(Gtk.MenuItem(label="one"))
menu.show_all()
window.show_all()
GLib.timeout_add(3000, lambda: menu.popup_at_widget(window, 1, 1, None))
Gtk.main()
PY
    act "exec_cmd('env GDK_BACKEND=x11 python3 -I /tmp/menu.py')" 2
    bar() { grim -g "0,0 400x28" -t ppm - | md5sum; }
    local before; before="$(bar) $(hyprctl -j clients | jq length)"; sleep 3
    check "the menu of an X11 program is not counted" "$(bar) $(($(hyprctl -j clients | jq length) - 1))" "$before"
}

screens() {
    open a
    hyprctl output create headless OTHER > /dev/null; sleep 1.5
    act 'focus({ monitor = "OTHER" })'
    open b
    local there; there="$(used)"
    check "b is on the other screen" "$(hyprctl -j activeworkspace | jq -r .monitor)" OTHER
    act 'focus({ window = "title:^a$" })'
    # Workspace 1, a, that of the other screen, b.
    sign; picture screens
    line 3
    check "a window on another screen gets the keyboard there" "$(used) $(typing)" "$there b"
    act 'focus({ window = "title:^a$" })'
    hyprctl output remove OTHER > /dev/null; sleep 1.5
    # Where the mouse is is known again once it has moved.
    outer pointer move 1 1; sleep 0.3
    sign; line 3
    check "its windows are in the list when it is gone" "$(used | cut -d' ' -f1) $(typing)" "b b"
}

# Holds Super, or the key $holder, and presses Tab so many times, with Shift for a number below 0. With a second argument
# the key is held for so many milliseconds more, else it is let go at once.
holder=Super_L modifier=logo
tab() {
    local presses=() times=${1#-}
    [ "$1" -gt 0 ] || presses=(-M shift)
    while [ "$times" -gt 0 ]; do presses+=(-k Tab -s 60); times=$((times - 1)); done
    [ "$1" -gt 0 ] || presses+=(-m shift)
    wtype -s 200 -P $holder -M $modifier -s 60 "${presses[@]}" -s "${2:-1}" -m $modifier -p $holder -s 200; sleep 0.4
}
# Whether the windows are shown to step through.
stepper() { hyprctl -j layers | grep -c '"namespace": "mgem-stepper"'; }

step() {
    tab 1
    check "without a window nothing happens" "$(used)" "null on null"
    open a b
    act 'focus({ workspace = 2 })'
    open c d
    # Used last: d, c, b, a.
    tab 1
    check "Super+Tab goes to the window used before" "$(used) $(typing)" "c on 2 c"
    tab 1
    check "and back" "$(used) $(typing)" "d on 2 d"
    tab 2
    check "twice goes one further, on another workspace" "$(used) $(typing)" "b on 1 b"
    # b, d, c, a.
    tab -1
    check "with Shift it is the one used longest ago" "$(used) $(typing)" "a on 1 a"
    tab 4
    check "round to the first again" "$(used) $(typing)" "a on 1 a"
    # a, b, d, c.
    tab 3 1500 & sleep 1.4
    check "what one steps through is shown" "$(stepper) $(used)" "1 a on 1"
    picture step
    wait %% 2> /dev/null; wait $!
    check "and gone when the key is let go" "$(stepper) $(used)" "0 c on 2"
    tab 1
    check "the one passed on the way there does not count as used" "$(used) $(typing)" "a on 1 a"
    tab 1
    # c, a, b, d. One closes while one is at it.
    tab 1 1500 & sleep 0.9
    lua "hl.dispatch(hl.dsp.window.close({ window = 'title:^a\$' }))" 0.1
    wait $!
    check "one that closes meanwhile is not gone to" "$(used) $(typing)" "c on 2 c"
    act 'focus({ workspace = 5 })'
    tab 1
    check "from an empty workspace the first is the one used last" "$(used) $(typing)" "c on 2 c"
    act 'focus({ workspace = 1 })'
    point 1200 650; click; sleep 0.3
    check "the desktop has the keyboard" "$(typing)" ""
    tab 1
    check "from the desktop too" "$(used) $(typing)" "b on 1 b"
    tab 1 900 & sleep 0.75
    hyprctl reload > /dev/null; sleep 1.2
    check "when Hyprland reads its files anew the box goes" "$(stepper)" 0
    wait
    tab 1; tab 1
    check "and the keys work after it" "$(used) $(typing)" "b on 1 b"
}

keys() {
    open a b c
    echo '{ "keys": { "window_next": ["ALT + Tab", "F9"], "window_previous": [] } }' > ~/.config/mgem/shortcuts.json; sleep 1.5
    tab 1
    check "the keys can be changed" "$(used)" "c on 1"
    holder=Alt_L modifier=alt; tab 2
    check "Alt is held in the place of Super" "$(used) $(typing)" "a on 1 a"
    type -k F9
    check "a key alone goes to the one used before at once" "$(used) $(typing) $(stepper)" "c on 1 c 0"
    rm ~/.config/mgem/shortcuts.json; sleep 1.5
    holder=Super_L modifier=logo
    local shell; shell="$(hyprctl -j layers | jq '[.. | objects | select(.namespace? == "mgem-bar").pid][0]')"
    kill -STOP "$shell"; tab 1; kill -CONT "$shell"; sleep 0.5
    check "while mgem-shell hangs they work too" "$(used) $(typing) $(stepper)" "a on 1 a 0"
    hyprctl eval "hl.exec_cmd('mgem-lock')" > /dev/null; sleep 3
    check "the screen is locked" "$(hyprctl -j locked | jq .locked)" true
    tab 1 1200 & sleep 0.9
    check "nothing is shown there" "$(stepper)" 0
    wait
    check "nor is a window gone to" "$(used)" "a on 1"
    picture locked
}

"$1"
exit "$failed"
