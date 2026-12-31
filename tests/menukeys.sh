#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the menus by keys in a real MGEM session:
#   menukeys.sh open      the key that opens and closes them, and who has the keyboard then
#   menukeys.sh letters   from menu to menu by letters, and on to the items
#   menukeys.sh items     h, j, k and l in other menus, what is under an item, other alphabets
#   menukeys.sh states    full screen, the launcher, a menu or a question open, a picture being taken
#   menukeys.sh locked    the locked screen
#   menukeys.sh asked     while a password is asked for
#   menukeys.sh screens   two screens
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export XDG_CURRENT_DESKTOP=MGEM:Hyprland

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-$1.png" 2> /dev/null; }
layer() { hyprctl -j layers | grep -c "\"namespace\": \"$1\""; }
# 1 while a menu of the bar, or a list hanging from it, is open.
open() { sleep 0.3; [ "$(layer mgem-sheet)" -gt 0 ] && echo 1 || echo 0; }
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" / ")'; }
# The key for the menus, and a key with Shift.
menus() { type -M logo -k x -m logo; sleep 0.4; }
shifted() { type -M shift -k "$1" -m shift; }
# Where the middle of the lit name in the bar is, on the screen that begins at $1, or "none".
lit() {
    sleep 0.4
    grim -t ppm -g "${1:-0},4 700x20" - | python3 -c '
import sys
data = sys.stdin.buffer.read()[-700 * 20 * 3:]
# A lit name is dark for most of its height, which no letter is.
dark = [sum(data[(y * 700 + x) * 3 + 1] < 80 for y in range(20)) >= 13 for x in range(700)]
found = [x for x in range(700) if dark[x]]
# One name at a time is lit. The sign of the first one has light lines through its middle.
print((found[0] + found[-1]) // 2 if found and found[-1] - found[0] > 16 else "none")'
}
# A terminal that keeps what is typed in it.
terminal() {
    kitty --title terminal sh -c 'stty -icanon -echo; cat >> /tmp/keys' 2> /dev/null & sleep 2.5
}
typed() { : > /tmp/keys; type "${1:-abc}"; cat /tmp/keys; }
# A made-up program in use with the menus Find, Format, Help and Jobs. What is chosen in them goes to /tmp/chosen.
made_menus() {
    python3 -c '
import json, socket, sys
texts = ("Apple", "Banana", "Hat", "Jam", "\u042f\u0440\u0434")
items = [{"text": text, "enabled": True, "present": True} for text in texts]
menus = [{"title": title, "items": items} for title in ("Find", "Format", "Help", "Jobs")]
end = socket.socket(socket.AF_UNIX)
end.connect(sys.argv[1])
end.sendall((json.dumps({"name": "Made", "active": True, "menus": menus}) + "\n").encode())
for line in end.makefile():
    print(json.loads(line).get("text"), flush=True)' "$XDG_RUNTIME_DIR/mgem-menus-$WAYLAND_DISPLAY" > /tmp/chosen &
    sleep 1
}
chosen() { sleep 0.4; tail -n 1 /tmp/chosen; }

# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.7

case "$1" in
open)
    terminal
    check "the terminal has the keyboard" "$(typed)" abc
    menus
    check "the key opens the menus" "$(open)" 1
    desk="$(lit)"
    check "with the first one" "$([ "$desk" != none ] && [ "$desk" -lt 50 ] && echo desk || echo "$desk")" desk
    picture menukeys-light
    check "and what is typed does not reach the window" "$(typed qqq)" ""
    menus
    check "pressed again it closes them" "$(open)" 0
    check "and the window has the keyboard again" "$(typed)" abc
    menus; type -k Escape
    check "Escape closes them too" "$(open) $(typed)" "0 abc"
    kitty --title other sh -c 'stty -icanon -echo; cat >> /tmp/other' 2> /dev/null & other=$!; sleep 2.5
    hyprctl dispatch 'hl.dsp.focus({ window = "title:^terminal$" })' > /dev/null; sleep 0.3
    mkdir -p ~/.config/mgem; echo '{"clickFocus": false}' > ~/.config/mgem/settings.json; sleep 1.2
    # The pointer is over the other window, which does not have the keyboard.
    before="$(hyprctl -j activewindow | jq -r .title)"
    menus; menus
    check "the window that had the keyboard has it again, wherever the pointer lies" \
        "$(hyprctl -j activewindow | jq -r .title) $(typed)" "$before abc"
    echo '{}' > ~/.config/mgem/settings.json
    kill "$other"; sleep 0.8
    point 1200 650; click
    check "a click gives the desktop the keyboard" "$(typed)" ""
    menus
    check "the key opens them then too" "$(open)" 1
    menus
    point 640 400; click
    printf 'one\n' > ~/a.txt; mgem-text ~/a.txt > /tmp/text.log 2>&1 & sleep 2.5
    menus; type f
    check "a program's own menus are there" "$([ "$(lit)" != "$desk" ] && echo other)" other
    type j -k Return; sleep 1
    check "and what is chosen there is done" "$(titles)" "New text / a.txt / terminal"
    check "the new window has the keyboard" "$(hyprctl -j activewindow | jq -r .title)" "New text" ;;
letters)
    made_menus
    menus
    place=("$(lit)")
    for _ in 1 2 3 4 5; do type l; place+=("$(lit)"); done
    check "l goes through the menus" "$(printf '%s\n' "${place[@]}" | sort -nu | paste -sd' ')" "${place[*]}"
    type l; check "and around" "$(lit)" "${place[0]}"
    type h; check "h goes back" "$(lit)" "${place[5]}"
    type -k Right; check "as do the arrows" "$(lit)" "${place[0]}"
    type f; check "a letter goes to the menu with that name" "$(lit)" "${place[1]}"
    type f; check "again to the next with the same" "$(lit)" "${place[2]}"
    type f; check "and around" "$(lit)" "${place[1]}"
    type j; type -k Escape
    menus; shifted h
    check "Shift and h go to the menu with that letter" "$(lit)" "${place[3]}"
    shifted j
    check "and so does Shift and j" "$(lit)" "${place[4]}"
    type d; check "d goes back to the first" "$(lit)" "${place[0]}"
    type d; check "where it stays" "$(lit) $(open)" "${place[0]} 1"
    type f; type j
    check "j moves into the menu" "$(lit)" "${place[1]}"
    type b -k Return
    check "and a letter is then for its items" "$(chosen) $(open)" "Banana 0"
    for key in "-k Down" "-k Up" "k" "-k Home" "-k End"; do
        menus; type f
        # shellcheck disable=SC2086
        type $key
        type f
        check "after $key letters stay in the menu" "$(lit)" "${place[1]}"
        type h; type h
        type f
        check "also in the menu beside, after $key" "$(lit)" "${place[5]}"
        type -k Escape
    done
    # As a Russian layout has them: what stands where H is does not go beside, and its own letters jump.
    menus; type f; type j; type -k Cyrillic_er
    check "a letter that is not Latin does not move to another menu" "$(lit) $(open)" "${place[1]} 1"
    type -k Cyrillic_ya -k Return
    check "it jumps to the item that begins with it" "$(chosen | od -An -tx1 | tr -d ' \n')" d0afd180d0b40a
    menus; type f; type j; shifted j; type -k Return
    check "Shift and j jump to an item then" "$(chosen)" Jam
    point "${place[1]}" 14; click; sleep 0.4
    type h -k Escape
    point "${place[1]}" 14; click; sleep 0.4
    type b -k Return
    check "in a menu opened with the mouse letters are for items" "$(chosen)" Banana
    point "${place[1]}" 14; click; sleep 0.4
    type f
    check "also the letter of another menu" "$(lit)" "${place[1]}"
 ;;
items)
    export XDG_CURRENT_DESKTOP=MGEM:Hyprland
    point 1200 650; click right; sleep 0.4
    type jk -k Return; sleep 1.5
    first="$(titles)"
    check "j and k move in the menu of the right button" "$first" "Control Panel"
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.8
    point 1200 650; click right; sleep 0.4
    type -k Up -k Return; sleep 1.5
    check "as the arrows do" "$(titles)" "$first"
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.8
    point 600 400
    terminal
    hyprctl dispatch 'function() mgem.set("strip", "1") end' > /dev/null; sleep 0.8
    # View, then "Layouts", which is under the three modes, Title bars and Same width. The pointer is where no menu
    # comes, which would mark the item under it.
    point 1250 700
    menus; type v
    view="$(lit)"
    type jjjjjjl; sleep 0.4
    picture menukeys-layouts
    type h; sleep 0.4
    check "h leads back out of what is under an item" "$(lit) $(open)" "$view 1"
    type l; sleep 0.4; type -k Left; sleep 0.4
    check "and so does Left" "$(lit) $(open)" "$view 1"
    type h
    check "from the menu itself they go to the one beside" "$([ "$(lit)" != "$view" ] && echo beside)" beside
    type -k Escape
    cat > ~/.config/mgem/settings.json << 'END'
{"dark": true}
END
    sleep 1.5; menus; type j; picture menukeys-dark
    type -k Escape ;;
states)
    terminal
    hyprctl dispatch 'function() mgem.fullscreen.whole() end' > /dev/null; sleep 0.8
    menus
    check "over a window that fills the screen nothing opens" "$(open) $(typed)" "0 abc"
    hyprctl dispatch 'function() mgem.fullscreen.whole() end' > /dev/null; sleep 0.8
    hyprctl dispatch 'function() mgem.fullscreen.within() end' > /dev/null; sleep 0.8
    menus
    check "with full screen in the window they open" "$(open)" 1
    menus
    mgem launch; sleep 1
    check "the launcher is open" "$(layer mgem-launcher)" 1
    menus
    check "the menus take its place" "$(layer mgem-launcher) $(open)" "0 1"
    type -k Escape
    check "and the window has the keyboard after them" "$(typed)" abc
    point 90 14; click; sleep 0.4
    check "a menu opened with the mouse is open" "$(open)" 1
    menus
    check "the key closes it" "$(open) $(typed)" "0 abc"
    point 1200 650; click right; sleep 0.5
    menus
    check "with a menu of the right button open the menus open" "$(open) $([ "$(lit)" != none ] && echo lit)" "1 lit"
    type j; picture menukeys-over-right
    type -k Escape
    check "and it is gone" "$(typed)" abc
    check "nothing was chosen in it" "$(titles)" terminal
    quickshell ipc --path /usr/share/mgem/apps/shell.qml call shell say "Something to read" > /dev/null; sleep 1.2
    menus
    check "over a question the menus open" "$(open)" 1
    menus
    # A question takes Return only once it has had the keyboard for a moment.
    sleep 1
    type -k Return; sleep 0.8
    check "and the question has the keyboard again" "$(titles)" terminal
    mgem-screenshot part > /tmp/shot.log 2>&1 & sleep 2.5
    check "a picture is being chosen" "$(layer mgem-capture)" 1
    menus
    check "nothing opens then" "$(open)" 0
    type -k Escape; sleep 0.8
    check "and Escape still leaves the picture" "$(layer mgem-capture)" 0 ;;
locked)
    terminal
    mgem-lock > /tmp/lock.log 2>&1 & sleep 2
    check "the screen is locked" "$(hyprctl -j locked | jq -r .locked)" true
    menus
    check "nothing opens" "$(layer mgem-sheet)" 0
    check "and it stays locked" "$(hyprctl -j locked | jq -r .locked)" true ;;
asked)
    . /mgem/tests/made_up_system.sh
    echo "Set the clock" > "$state/ask"; sleep 1.5
    check "a password is asked for" "$(layer mgem-password)" 1
    menus
    check "nothing opens" "$(layer mgem-sheet)" 0
    type "open sesame" -k Return; sleep 0.5
    check "and the password is asked for on" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock" ;;
screens)
    hyprctl output create headless OTHER > /dev/null; sleep 2
    other="$(hyprctl -j monitors | jq '.[] | select(.name == "OTHER") | .x')"
    hyprctl dispatch 'hl.dsp.focus({ monitor = "OTHER" })' > /dev/null; sleep 0.5
    menus
    check "the menus open on the screen in use" "$([ "$(lit "$other")" != none ] && echo there) $(lit)" "there none"
    hyprctl dispatch "hl.dsp.focus({ monitor = 0 })" > /dev/null; sleep 0.5
    menus
    check "the key closes them from the other screen too" "$(open)" 0
    menus
    check "and opens them there" "$([ "$(lit)" != none ] && echo there) $(lit "$other")" "there none" ;;
esac
exit "$failed"
