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
#   windows.sh kinds     menus, notices and pictures of X11 programs, which are no windows
#   windows.sh hide      hiding windows and having them back, from the menu, the keys and the question at logout
#   windows.sh modes     the same in each mode
#   windows.sh passed    what Super+Tab makes of hidden windows, and all of them at once
#   windows.sh named     the same on workspaces with a name, and what cannot be hidden
#   windows.sh together  the same with stacks, full screen, and several workspaces
#   windows.sh dialogs   the same with dialogs
#   windows.sh lost      hidden windows when a program asks for one, or a screen goes
#   windows.sh again     the same when something is started again, and on a locked screen
#   windows.sh taken     hiding, showing and stepping while something else keeps the keyboard
#   windows.sh step      stepping through the windows with Super+Tab
#   windows.sh keys      the same with other keys, with an mgem-shell that hangs, and on a locked screen
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# The keyboard of "type" has its keys in other places than a real one. The sign stands right after the menus.
by_name() { echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua; }
look() {
    echo "{\"barHidden\": \"notices,workspaces,background,vpn,layout,volume,battery,awake\",
        \"barParts\": [{\"name\": \"windows\", \"zone\": \"left\"}]${1:-}}" > ~/.config/mgem/settings.json; sleep 1.2
}
by_name; look; hyprctl reload > /dev/null; sleep 0.5; hyprctl dismissnotify > /dev/null
SIGN=185
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.4}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.4}"; }
# Opens terminals that write down what is typed in them, up to Return, in a file with their title.
open() {
    local title
    for title in "$@"; do
        act "exec_cmd([[kitty -o confirm_os_window_close=0 --title $title sh -c 'while read -r a; do
            echo \$a > /tmp/typed-$title; done']])" 0.9
    done
}
used() { hyprctl -j activewindow | jq -r '"\(.title) on \(.workspace.name)"'; }
# Types into whatever has the keyboard and prints which of the terminals got it.
typing() {
    rm -f /tmp/typed-*; type "x"; type -k Return; sleep 0.2
    find /tmp -maxdepth 1 -name 'typed-*' | sed 's/.*typed-//'
}
picture() { grim "/mgem/.project/tools/check/tmp-windows-$1.png"; }
# Clicks the sign.
sign() { point "$SIGN" 14; click; sleep 0.3; }
# Clicks "Hide this window", with 0, or "Show all hidden", with 1. The menu is open.
choice() { point "$((SIGN + 40))" $((46 + 26 * $1)); click; sleep 0.5; }
# Clicks a line of the list below them, the first being 0.
line() { point "$((SIGN + 40))" $((108 + 26 * $1)); click; sleep 0.4; }
shell() { hyprctl -j layers | jq '[.. | objects | select(.namespace? == "mgem-bar").pid][0]'; }
go_to() { lua "mgem.switching.go(hl.get_window('title:^$1\$').address)"; }
close() { lua "hl.dispatch(hl.dsp.window.close({ window = 'title:^$1\$' }))" 0.6; }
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
    sign; type -k Down -k Down -k Down -k Return; sleep 0.4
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
    act 'event("mgem-whole")' 0.8
    check "and keeps the keyboard when a hint comes" "$(used) $(typing)" "b on 1 b"
    sleep 3.5
    check "and keeps the keyboard when the hint on the full screen goes" "$(used) $(typing)" "b on 1 b"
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
        "$(grep -hE '^[^#]*quickshell .*--path' /mgem/bin/* | grep -vE 'quickshell (ipc|.*--no-detailed-logs)')" ""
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
    seq 1 90 > /tmp/titles
    titled /tmp/titles wayland 11
    check "all are open" "$(hyprctl -j clients | jq length)" 90
    local shell before; shell="$(shell)"
    # In hundredths of a second.
    busy() { sed 's/.*) //' "/proc/$shell/stat" | awk '{ print $12 + $13 }'; }
    before="$(busy)"; sign; picture many; sleep 1; before=$(($(busy) - before))
    check "the menu costs mgem-shell little" "$([ "$before" -lt 40 ] && echo yes || echo "$before")" yes
    type -k End; sleep 0.3; picture many-end
    check "the menu goes to the lower edge of the screen" "$(paper 300 713)" yes
    # Hyprland cannot tell of all in one event.
    type -k Return; sleep 0.5
    check "the last line of a long menu is the window used longest ago" "$(used)" "1 on 1"
    sign; line 2
    check "and the first ones" "$(typing | grep -c .)" 1
    tab -7 1500 & sleep 1.6
    check "many are shown to step through" "$(stepper)" 1
    picture many-step
    wait $!
    lua 'mgem.hiding.hide()'; local was; was="$(hidden)"
    tab -1
    check "a hidden one is reached beyond all of them" "$was $(hidden) $(used)" "$was  $was on 1"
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
    before="$(bar) $(hyprctl -j clients | jq length)"; sleep 3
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

# Holds Super, or the key $holder, and presses Tab so many times, with Shift for a number below 0. With a second
# argument the key is held for so many milliseconds more, else it is let go at once.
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
    lua 'pcall(mgem.switching.passing, function() error("a fault") end)'
    to c; to d; to b; tab 1
    check "a fault on the way does not end the order of use" "$(used)" "d on 2"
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
    local shell; shell="$(shell)"
    kill -STOP "$shell"; tab 1; kill -CONT "$shell"; sleep 0.5
    check "while mgem-shell hangs they work too" "$(used) $(typing) $(stepper)" "a on 1 a 0"
    # What is heard and looked at while someone steps, as Hyprland's part asks for it.
    lua 'local on, timer = hl.on, hl.timer
        hl.on = function(name, run)
            local found = on(name, run)
            if name == "input.keyboard.key" then heard = found end
            return found
        end
        hl.timer = function(run, options)
            local found = timer(run, options)
            if options.type == "repeat" then looked = found end
            return found
        end'
    tab 1
    check "nothing listens to the keyboard after that" "$(used) $(hyprctl repl \
        'return tostring(heard:is_active()) .. " " .. tostring(looked:is_enabled())')" "c on 1 false false"
    # A keyboard that goes with Super held down.
    wtype -s 200 -P Super_L -M logo -s 60 -k Tab -s 9000 & sleep 1
    check "someone steps" "$(stepper)" 1
    kill -9 $!; sleep 0.6
    check "it ends when the keyboard goes" "$(stepper) $(used)" "0 a on 1"
    # Hyprland itself still takes Super for held, as after any keyboard made by a program that goes.
    type -M logo -m logo
    check "and the next key is only that" "$(typing) $(used)" "a a on 1"
    hyprctl eval "hl.exec_cmd('mgem-lock')" > /dev/null; sleep 3
    check "the screen is locked" "$(hyprctl -j locked | jq .locked)" true
    tab 1 1200 & sleep 0.9
    check "nothing is shown there" "$(stepper)" 0
    wait
    check "nor is a window gone to" "$(used)" "a on 1"
    picture locked
}

cat > /tmp/kinds.py <<'PY'
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, Gdk
def show(title, kind, hint):
    window = Gtk.Window(type=kind, title=title)
    window.set_type_hint(hint)
    window.set_default_size(200, 120)
    window.show_all()
    return window
shown = [show("x11", Gtk.WindowType.TOPLEVEL, Gdk.WindowTypeHint.NORMAL)] + [
    show(hint.value_nick, Gtk.WindowType.POPUP, hint) for hint in (Gdk.WindowTypeHint.SPLASHSCREEN,
        Gdk.WindowTypeHint.NOTIFICATION, Gdk.WindowTypeHint.TOOLTIP)]
Gtk.main()
PY

kinds() {
    open a
    act "exec_cmd('env GDK_BACKEND=x11 python3 -I /tmp/kinds.py')" 2.5
    check "Hyprland has five windows" "$(hyprctl -j clients | jq length)" 5
    to a; to x11; tab 1
    check "a window is stepped to" "$(used)" "a on 1"
    tab -1
    check "and none that is not one" "$(used)" "x11 on 1"
    tab 2
    check "there are two" "$(used)" "x11 on 1"
    hyprctl reload > /dev/null; sleep 1; to a; tab -1
    check "also when Hyprland has read its files anew" "$(used)" "x11 on 1"
    # Workspace 1, x11, a.
    sign; picture kinds; line 2
    check "the menu has two as well" "$(used)" "a on 1"
    . /mgem/tests/made_up_system.sh; sleep 2.5
    echo "Set the clock" > "$state/ask"; sleep 1.2
    check "a password is asked for" "$(hyprctl -j layers | grep -c '"namespace": "mgem-password"')" 1
    tab 1 1200 & sleep 0.9
    check "nothing is shown over that" "$(stepper)" 0
    wait $!
}

# Prints of each window its name, workspace, place, size, and whether it floats and fills the screen. Where a strip is,
# the places are counted from its start, since it is moved to show the window in use.
places() {
    hyprctl -j clients | jq -c --arg mode "$(mgem mode)" '
        (if $mode == "strip" then map(.at[0]) | min else 0 end) as $start
        | sort_by(.title)[] | [.title, .workspace.name, .at[0] - $start, .at[1], .size, .floating, .fullscreen]' | tr '\n' ' '
}
hidden() {
    hyprctl -j clients | jq -r '[.[] | select(.workspace.name == "special:mgem-hidden").title] | sort | join(" ")'
}
to() { act "focus({ window = 'title:^$1\$' })"; }
hide_key() { type -M logo -k n -m logo; sleep 0.5; }
show_key() { type -M logo -M shift -k n -m shift -m logo; sleep 0.6; }

# Asks to log out, by "Log out...", third from the lower end of the first menu.
leave() { point 30 14; click; type -k Up -k Up -k Up -k Return; sleep 1.5; }
# Has that question show the hidden windows.
show_hidden() {
    local x y; read -r x y < <(hyprctl -j activewindow | jq -r '"\(.at[0] + 60) \(.at[1] + .size[1] - 30)"')
    point "$x" "$y"; click; sleep 0.8
}

hide() {
    sign; choice 0
    check "without a window none can be hidden" "$(shown) $(hidden)" "yes "
    type -k Escape
    open a b c
    lua "hl.dispatch(hl.dsp.window.move({ x = 100, y = 90, window = 'title:^b\$' }))"
    local before; before="$(places)"
    # To the front too, as with a click.
    lua 'mgem.switching.go(hl.get_window("title:^b$").address)'
    sign; choice 0; picture hide
    check "the menu hides the window in use, and the next has the keyboard" "$(hidden) $(used) $(typing)" "b c on 1 c"
    sign; picture hidden; choice 1
    check "and shows it again in its place" "$(places)" "$before"
    check "while the one in use stays that" "$(used) $(typing)" "c on 1 c"
    # Where b and c both are.
    point 640 400; click; sleep 0.3
    check "and in front" "$(used)" "c on 1"
    sign; choice 1
    check "with none hidden there is none to show" "$(shown)" yes
    type -k Escape
    # Workspace 1, c, a, Hidden, b.
    to b; hide_key; act 'focus({ workspace = 4 })'
    sign; line 4
    check "one that is chosen in the menu comes back alone" "$(used) $(typing)" "b on 1 b"
    point 1200 650; click; sleep 0.3
    check "the desktop has the keyboard" "$(typing)" ""
    hide_key
    check "from there the key hides none" "$(hidden)" ""
    to b; hide_key; to a; hide_key
    leave; picture logout
    check "logging out asks first" "$(used | cut -d' ' -f1-2)" "Log out"
    show_hidden
    check "and shows the hidden windows when asked to" "$(hidden) $(hyprctl -j clients | jq length)" " 3"
    act 'focus({ workspace = 5 })'; open d; hide_key; leave; show_hidden
    check "one that was alone has the keyboard then" "$(used) $(typing)" "d on 5 d"
}

modes() {
    local before
    open a b c
    lua "hl.dispatch(hl.dsp.window.move({ x = 100, y = 90, window = 'title:^b\$' }))"
    for mode in desktop strip grid; do
        mgem mode $mode; sleep 0.6
        # In a grid the first of three leaves another division of the screen behind.
        for name in b c; do
            to $name; sleep 0.2; before="$(places)"; hide_key
            check "$mode: $name is hidden" "$(hidden)" $name
            check "$mode: the others have the room" "$(places | grep -o special | wc -l) $(used | cut -d' ' -f2-)" "1 on 1"
            show_key; to $name; sleep 0.2
            check "$mode: $name comes back to its place" "$(places)" "$before"
        done
    done
}

passed() {
    open a b c
    to a; to b; to c; hide_key
    tab 1
    check "Super+Tab passes a hidden one over" "$(used) $(hidden)" "a on 1 c"
    tab -1
    check "and comes to it last" "$(used) $(typing) $(hidden)" "c on 1 c "
    hide_key; mgem mode strip; sleep 0.6; show_key
    check "one that comes back to another mode follows that" "$(places | grep -o 'false,0' | wc -l)" 3
    hide_key; hide_key; hide_key
    check "all can be hidden" "$(hidden) $(used)" "a b c null on null"
    hide_key
    show_key
    check "and come back, one of them with the keyboard" "$(hidden) $(typing | wc -l)" " 1"
    # In a strip the keyboard goes to a neighbour on the way.
    open d
    local found=""
    for pair in "a b" "b d" "d a"; do
        to c; hide_key; to "${pair% *}"; to "${pair#* }"; show_key; tab 1
        found+="$(used | cut -d' ' -f1)"
    done
    check "coming back does not count as use of another" "$found" abd
}

named() {
    local before name
    for name in "my mail" empty special; do
        act "focus({ workspace = 'name:$name' })"; open "${name% *}"
        before="$(places)"; hide_key
        check "one on \"$name\" is hidden" "$(hidden)" "${name% *}"
        act 'focus({ workspace = 1 })'; show_key
        check "and comes back there" "$(places) $(hyprctl -j activeworkspace | jq -r .name)" "$before 1"
        go_to "${name% *}"; hide_key; go_to "${name% *}"
        check "also when it is gone to" "$(places) $(used)" "$before ${name% *} on $name"
    done
    act 'focus({ workspace = 1 })'; open a
    lua "hl.dispatch(hl.dsp.window.pin({ window = 'title:^a\$' }))"; to a; hide_key
    check "a pinned one stays" "$(hyprctl -j activewindow | jq -c '[.pinned, .tags]') $(hidden)" "[true,[]] "
}

# A program with a window for each of the names after the first word, which is when the first of them asks something.
cat > /tmp/asking.py <<'PY'
import sys, gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib
def show(title):
    window = Gtk.Window(title=title)
    window.set_default_size(500, 300)
    window.show_all()
    return window
windows = [show(title) for title in sys.argv[2:]]
def ask():
    Gtk.MessageDialog(transient_for=windows[0], modal=True, text="Save?", buttons=Gtk.ButtonsType.OK,
        title="dialog").show_all()
GLib.timeout_add(int(sys.argv[1]), ask)
Gtk.main()
PY
asking() { act "exec_cmd('env GDK_BACKEND=wayland python3 -I /tmp/asking.py $1')" "$2"; }

together() {
    open a b c d
    mgem mode strip; sleep 0.6
    # The strip is a, d, c, b.
    to b; lua 'mgem.stacks.move("left")' 0.6
    local before stack; before="$(places)"; stack="$(hyprctl -j activewindow | jq '.grouped | length')"
    check "there is a stack" "$stack" 2
    hide_key
    check "a stack is hidden as one" "$(hidden | wc -w)" 2
    show_key; to b
    check "and comes back as one" "$(places) $(hyprctl -j activewindow | jq '.grouped | length')" "$before 2"
    mgem mode desktop; sleep 0.6
    to b; before="$(places)"; hide_key; tab -1
    check "on a desktop too" "$(places) $(hidden)" "$before "
    to d; before="$(places)"; lua 'mgem.fullscreen.whole()'; hide_key
    check "one that fills the screen is hidden" "$(hidden)" d
    show_key; to d
    check "and fills it again" "$(hyprctl -j activewindow | jq -c '[.at, .size, .fullscreen]')" "[[0,0],[1280,720],2]"
    lua 'mgem.fullscreen.whole()'
    check "until it goes back to its place" "$(places)" "$before"
    act 'focus({ workspace = 2 })'; open e; hide_key
    act 'focus({ workspace = 1 })'; to d; hide_key
    act 'focus({ workspace = 3 })'; open f
    show_key
    check "all come back to their own workspaces, and nothing else is shown" "$(hidden)$(used) $(hyprctl -j clients |
        jq -r '[.[] | select(.title == "d" or .title == "e").workspace.name] | sort | join(" ")') $(typing)" "f on 3 1 2 f"
}

dialogs() {
    local before
    open d
    asking "600 parent" 2.5
    check "a dialog is open" "$(used)" "dialog on 1"
    before="$(places)"; hide_key
    check "it is hidden with its window" "$(hidden)" "dialog parent"
    go_to parent
    check "and comes back with it" "$(places)" "$before"
    to parent; hide_key; go_to dialog
    check "and the other way round" "$(places)" "$before"
    close dialog; close parent
    asking "3000 parent" 1.5
    to parent; hide_key
    check "its window is hidden before it asks" "$(hidden)" parent; sleep 3
    check "a dialog of a hidden window is seen" "$(hidden) $(used)" "parent dialog on 1"
    show_key; close dialog; close parent
    # Two windows of one program, of which the first asks.
    asking "600 first second" 2.5
    to second; hide_key
    check "with another window of the program it stays" "$(hidden)" second
    show_key; to first; to dialog; before="$(places)"; hide_key
    check "and goes with its own" "$(hidden)" "dialog first"
    go_to first
    check "which has it when it comes back" "$(hidden) $(places)" " $before"
}

lost() {
    open a b
    local before; before="$(places)"
    hide_key; to b
    check "one whose program asks for the keyboard comes back" "$(places) $(used) $(typing)" "$before b on 1 b"
    check "and the workspace of the hidden is not shown" "$(hyprctl -j monitors | jq -r '.[].specialWorkspace.name')" ""
    hide_key; lua 'hl.dispatch(hl.dsp.workspace.toggle_special("mgem-hidden"))' 0.6
    check "nor when it is asked for by itself" "$(hyprctl -j monitors | jq -r '.[].specialWorkspace.name')" ""
    show_key
    lua 'hl.dispatch(hl.dsp.workspace.toggle_special("mgem-hidden"))' 0.6
    check "nor with none hidden" "$(hyprctl -j monitors | jq -r '.[].specialWorkspace.name')" ""
    hyprctl output create headless OTHER > /dev/null; sleep 1.5
    act 'focus({ monitor = "OTHER" })'; open far
    check "far is on the other screen" "$(hyprctl -j activeworkspace | jq -r .monitor)" OTHER
    before="$(places)"; hide_key
    lua 'mgem.switching.go(hl.get_window("title:^far$").address)'
    check "one of another screen comes back to that" "$(places)" "$before"
    hide_key; hyprctl output remove OTHER > /dev/null; sleep 1.5; outer pointer move 1 1; sleep 0.3
    lua 'mgem.switching.go(hl.get_window("title:^far$").address)'
    check "or when that has gone to one that is there" "$(hidden) $(used | cut -d' ' -f1) $(typing)" " far far"
    check "where it is on the screen" "$(hyprctl -j activewindow | jq '.at[0] >= 0 and .at[0] < 1200')" true
}

again() {
    open a b
    local before shell; before="$(places)"
    to b; hide_key
    hyprctl reload > /dev/null; sleep 1; show_key
    check "one is found when Hyprland has read its files anew" "$(places)" "$before"
    to b; hide_key; shell="$(shell)"
    lua 'mgem.switching.leave_out({ hl.get_window("title:^a$").address })'
    kill -9 "$shell"; sleep 4
    # Workspace 1, a, Hidden, b.
    sign; picture restarted; line 3
    check "and in the menu of an mgem-shell that has crashed" "$(places) $(used)" "$before b on 1"
    tab 1
    check "what the one before said is no window is asked anew" "$(used)" "a on 1"
    to b; hide_key; XDG_CURRENT_DESKTOP=MGEM mgem reload; sleep 2; show_key
    check "after mgem reload" "$(places)" "$before"
    to b; hide_key; mgem reset all --yes > /dev/null 2>&1; sleep 3
    check "mgem reset leaves it hidden" "$(hidden)" b
    lua 'mgem.hiding.bring_back_all()' 0.6
    check "and it is found after that" "$(places)" "$before"
    by_name; look; hyprctl reload > /dev/null; sleep 1
    to b; lua "hl.dispatch(hl.dsp.window.move({ workspace = 'special:mgem-hidden', follow = false }))"
    act 'focus({ workspace = 3 })'; lua 'mgem.hiding.bring_back_all()'
    check "one that nothing is known of comes to the workspace in use" "$(hidden) $(hyprctl -j clients |
        jq -r '.[] | select(.title == "b").workspace.name')" " 3"
    to a; hide_key
    check "a is hidden" "$(hidden)" a
    lua "hl.dispatch(hl.dsp.window.close({ window = 'title:^a\$' }))" 0.6
    check "one can close while it is hidden" "$(hyprctl -j clients | jq length)" 1
    to b; hide_key; hyprctl eval "hl.exec_cmd('mgem-lock')" > /dev/null; sleep 3; show_key
    check "on a locked screen nothing comes back" "$(hyprctl -j locked | jq .locked) $(hidden)" "true b"
    to b; picture lost-locked
    check "and one that is asked for there leaves it locked" "$(hyprctl -j locked | jq .locked)" true
}

# A program that keeps the keyboard for itself, though it has no window.
cat > /tmp/taking.qml <<'QML'
import Quickshell
import Quickshell.Wayland
PanelWindow {
    anchors { bottom: true; right: true }
    implicitWidth: 60
    implicitHeight: 60
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
}
QML
taken() {
    local shell taking; shell="$(shell)"
    take() { quickshell --path /tmp/taking.qml > /dev/null 2>&1 & taking=$!; sleep 1.2; }
    open a b
    take; hide_key; sleep 0.6
    check "a window can be hidden" "$(hidden)" b
    kill $taking; sleep 0.8
    check "and the next has the keyboard afterwards" "$(used) $(typing)" "a on 1 a"
    take; show_key; sleep 0.6
    check "it comes back" "$(hidden)" ""
    kill $taking; sleep 0.8
    to b; hide_key; take; tab 1; sleep 0.6
    check "also by Super+Tab" "$(hidden)" ""
    kill $taking; sleep 0.8
    # A dialog that is hidden takes the window in use along.
    asking "600 parent" 2.5; to parent; take
    lua "mgem.hiding.hide(hl.get_window('title:^dialog\$'))" 1
    check "a dialog and its window can be hidden" "$(hidden)" "dialog parent"
    kill $taking; sleep 0.8
    check "and neither has the keyboard afterwards" "$(hidden) $(used)" "dialog parent b on 1"
    go_to parent; close dialog; close parent; to b; hide_key
    # The menu is open and nobody closes it.
    sign; kill -STOP "$shell"; show_key; sleep 0.6
    check "and when mgem-shell hangs with a menu open" "$(hidden)" ""
    kill -CONT "$shell"; type -k Escape; sleep 0.4
    act 'focus({ workspace = 4 })'; to a; hide_key; act 'focus({ workspace = 4 })'; open z
    sign; kill -STOP "$shell"; hide_key; sleep 0.6
    check "the last window can be hidden then" "$(hidden)" "a z"
    kill -CONT "$shell"; sleep 0.5; type -k Escape; sleep 0.6
    check "and no hidden one has the keyboard afterwards" "$(hidden) $(used) $(typing)" "a z null on null "
    to z
    check "it comes back when its program asks for it" "$(hidden) $(used)" "a z on 4"
}

"$1"
exit "$failed"
