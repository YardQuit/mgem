#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that a click gives a window the keyboard, whatever had it before: the desktop, the menu
# bar or another window. Runs inside a session on a screen of 1280 x 720 at scale 1, started by
# "dev session", which gives it "point", "click" and "type".
#   click_focus.sh pointer    where the focus follows the pointer
#   click_focus.sh click      where it goes by a click, as when nothing was chosen
#   click_focus.sh still      the first click in a window that opens under the pointer
#   click_focus.sh over       the pointer on its way over a window that floats and the laid out one behind it
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
# Types and tells what reached the terminal.
typed() { : > /tmp/keys; sleep 0.2; type abc; sleep 0.2; cat /tmp/keys; }

if [ "$1" = still ]; then
    mkdir ~/box; echo one > ~/box/one.txt
    point 353 228
    mgem-files ~/box > /dev/null 2>&1 & sleep 2.5
    double; sleep 1.5
    check "a double click without moving the pointer opens a file" "$(hyprctl -j clients | jq -r '.[].title' | grep -c 'Open with')" 1
    exit "$failed"
fi

if [ "$1" = over ]; then
    active() { hyprctl -j activewindow | jq -r .title; }
    mgem mode strip; sleep 0.5
    echo '{"stripLayouts": [{"name": "Code", "widths": [40, 60]}]}' > ~/.config/mgem/settings.json; sleep 1
    mgem-layout > /dev/null 2>&1 & sleep 3
    type -M ctrl -k Delete -m ctrl; sleep 1.5
    read -r x y w h < <(hyprctl -j clients | jq -r '.[] | select(.title == "Delete") | .at + .size | join(" ")')
    check "the window behind the question is laid out" "$(hyprctl -j clients | jq -c '[.[] | select(.title == "Layouts") | .floating]')" "[false]"
    # Away from the buttons, which change under the pointer.
    inside="$((x + 20)) $((y + h / 2))" outside="$((x - 40)) $((y + h / 2))"
    # The pointer is not in this picture.
    title() { grim -g "$x,$y ${w}x30" -t ppm - | sha256sum; }
    point $inside; sleep 0.5; before="$(title)"
    for turn in 1 2; do
        point $outside; sleep 0.5
        check "the question keeps the keyboard with the pointer beside it, $turn" "$(active)" Delete
        check "and its title looks the same, $turn" "$(title)" "$before"
        point $inside; sleep 0.5
        check "also with the pointer back on it, $turn" "$(active)" Delete
    done
    type -k Escape; sleep 0.5

    mgem-control > /dev/null 2>&1 & sleep 3
    hyprctl eval 'mgem.float()' > /dev/null; sleep 1
    read -r x y w h title < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-control") | .at + .size + [.title] | join(" ")')
    check "a window that floats has the keyboard" "$(active), $(hyprctl -j activewindow | jq .floating)" "$title, true"
    point $((x - 20)) $((y + h / 2)); sleep 0.5
    check "and keeps it with the pointer over the one behind" "$(active)" "$title"
    click; sleep 0.5
    check "a click gives it to the one behind" "$(active)" Layouts
    point $((x + 60)) $((y + 15)); sleep 0.5
    check "which keeps it with the pointer over the one that floats" "$(active)" Layouts
    click; sleep 0.5
    check "until a click there" "$(active)" "$title"
    echo '{"clickFocus": false}' > ~/.config/mgem/settings.json; sleep 1.5
    # Hyprland gives the keyboard at the second of two moves that come close after each other.
    point $((x - 22)) $((y + h / 2)); point $((x - 20)) $((y + h / 2)); sleep 0.5
    check "where the keyboard follows the pointer it goes to the one behind" "$(active)" Layouts
    point $((x + 58)) $((y + 15)); point $((x + 60)) $((y + 15)); sleep 0.5
    check "and back" "$(active)" "$title"
    exit "$failed"
fi

mkdir -p ~/.config/mgem
[ "$1" = pointer ] && echo '{"clickFocus": false}' > ~/.config/mgem/settings.json && sleep 1
kitty --title terminal -o remember_window_size=no -o initial_window_width=500 -o initial_window_height=300 \
    sh -c 'stty -icanon -echo; cat >> /tmp/keys' 2> /dev/null &
sleep 2
check "a new window has the keyboard" "$(typed)" abc
point 1200 650; click
check "the desktop takes it by a click" "$(typed)" ""
point 640 380; click
check "a click in the window gives it back" "$(typed)" abc
point 1200 650; click; click right; type -k Escape; sleep 0.3
point 640 380; click
check "also after the desktop's menu" "$(typed)" abc
point 30 14; click; sleep 0.3; type -k Escape; sleep 0.3
point 640 380; click
check "and after a menu of the bar" "$(typed)" abc
point 1200 650; click; point 640 218; click
check "a click on its title does the same" "$(typed)" abc

# The menu of the desktop lies over the window, which must not take the click from it.
point 370 200; click; click right; sleep 0.5; grim /mgem/.project/tools/check/tmp-click-menu.png 2> /dev/null
point 450 554; click; sleep 1.8
check "a menu over the window takes the click" "$(hyprctl -j clients | jq -r '.[].class' | grep -c mgem-control)" 1
grim /mgem/.project/tools/check/tmp-click-$1.png 2> /dev/null
exit "$failed"
