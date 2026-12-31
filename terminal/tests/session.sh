#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the terminal's window: typing, what is shown, its size, copying and pasting, and that the window and its
# shell end together. Runs inside a session on a screen of 1280 x 720 at scale 1, started by "terminal/dev session",
# which gives it "point", "click", "drag" and "type".
#   session.sh [item-test...]  with the test of what is drawn, which each build makes
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This types into windows, so it runs only in the container." >&2; exit 2; }
export LANG=C.UTF-8

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
# Waits until a command succeeds, at most five seconds.
until_so() { for _ in $(seq 50); do "$@" && return; sleep 0.1; done; return 1; }
windows() { hyprctl -j clients | jq '[.[] | select(.class == "mgem-terminal")] | length'; }
opened() { [ "$(windows)" = 1 ]; }
closed() { [ "$(windows)" = 0 ]; }
# Nothing in the container collects what ended, which stays as a zombie.
gone() { ! grep -q '^State:[^Z]*$' "/proc/$1/status" 2> /dev/null; }
window() { hyprctl -j clients | jq -r '.[] | select(.class == "mgem-terminal") | '"$1"; }
# Types a command line into the shell.
enter() { type "$1"; type -k Return; }
# Counts the pixels that are not paper in the first two lines, but for the first letter, where the cursor may be.
ink() {
    grim -g "$((x + 20)),$((y + 37)) 600x34" -t ppm - | tail -c $((600 * 34 * 3)) |
        od -An -v -tx1 -w3 | grep -vc 'fa fa fa'
}
# Counts the pixels of a colour, given as three numbers, on the screen.
pixels() {
    grim -t ppm /tmp/screen.ppm
    python3 -I -c 'import sys
data = open("/tmp/screen.ppm", "rb").read()[-1280 * 720 * 3:]
wanted = bytes(map(int, sys.argv[1:]))
print(sum(data[i:i + 3] == wanted for i in range(0, len(data), 3)))' "$@"
}

# The shell and the settings here are not those of a person.
HOME="$(mktemp -d)"; export HOME; mkdir -p ~/.config/mgem
unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_DATA_HOME XDG_CACHE_HOME
# Bash asks for pastes to be marked, and then none is refused.
printf "PS1='$ '; bind 'set enable-bracketed-paste off'\n" >> ~/.bashrc
mgem-terminal bash > /tmp/terminal.log 2>&1 &
until_so opened; sleep 1.5
place() { read -r x y wide high < <(window '[.at[], .size[]] | @tsv'); }
place

enter 'echo $$ > /tmp/shell; stty size > /tmp/size'
until_so [ -s /tmp/size ]
check "a shell starts and takes what is typed" "$(cat "/proc/$(cat /tmp/shell)/comm")" bash
check "it has 24 lines of 80" "$(cat /tmp/size)" "24 80"

# Ten cells of 8 x 17 pixels.
enter "clear; printf '\\033[48;2;10;200;30m          \\033[0m\\n'"
sleep 0.5
check "a colour is shown as it was given" "$(pixels 10 200 30)" 1360

enter "clear; printf '\\033]2;A title\\007'; seq 1 500; echo first word"
sleep 0.7
check "a program names the window" "$(window .title)" "A title"
# The second line from below: the last is the prompt. A cell more or less of the drag would show.
left=$((x + 8)) line=$((y + 30 + 7 + 22 * 17 + 8))
drag "$left" "$line" $((left + 4 * 8 + 4)) "$line"
type -M ctrl -M shift -k c -m shift -m ctrl
check "what is selected is copied" "$(wl-paste --no-newline)" first

# What the mouse selected is pasted by its middle button.
enter "clear; echo echo middle"; sleep 0.3
drag "$left" $((y + 45)) $((left + 10 * 8 + 4)) $((y + 45))
click middle; enter ' > /tmp/middle'; until_so [ -s /tmp/middle ]
check "the middle button pastes what the mouse selected" "$(cat /tmp/middle 2>&1)" middle

printf 'echo pasted > /tmp/pasted' | wl-copy
type -M ctrl -M shift -k v -m shift -m ctrl; type -k Return
until_so [ -s /tmp/pasted ]
check "a line is pasted" "$(cat /tmp/pasted 2>&1)" pasted
printf 'touch /tmp/ran\n' | wl-copy
type -M ctrl -M shift -k v -m shift -m ctrl; sleep 1
check "a line that would run at once is asked about" "$(windows)$(ls /tmp/ran 2> /dev/null)" 2
type -k Escape; sleep 0.3
enter 'touch /tmp/refused'; until_so [ -e /tmp/refused ]
check "and nothing of it is left when that is refused" "$(ls /tmp/refused /tmp/ran 2> /dev/null)" /tmp/refused

# With lines of one colour far above the screen.
enter "clear; for i in 1 2 3; do printf '\\033[48;2;200;10;90m%80s\\033[0m\\n' ''; done; seq 30"
sleep 0.5
check "what went out of view is not shown" "$(pixels 200 10 90)" 0
point $((x + 300)) $((y + 200))
type -M shift -k Prior -m shift; type -M shift -k Prior -m shift
check "Shift+PgUp brings it back" "$(pixels 200 10 90)" $((3 * 80 * 8 * 17))
type -M shift -k Next -m shift; type -M shift -k Next -m shift
check "and Shift+PgDown goes down again" "$(pixels 200 10 90)" 0
# Ten lines are out of view, of which one notch of the wheel brings three.
for _ in 1 2 3; do outer pointer scroll -15; done
sleep 0.3
check "three notches of the wheel bring nine lines" "$(pixels 200 10 90)" $((2 * 80 * 8 * 17))
type x; type -k BackSpace; sleep 0.3
check "typing goes to the prompt again" "$(pixels 200 10 90)" 0

enter "clear; printf '\\033[41m%10s\\033[0m\\n' ''"
sleep 0.3; light="$(grim -g "$((x + 20)),$((y + 40)) 1x1" -t ppm - | tail -c 3 | od -An -tx1)"
echo '{ "dark": true }' > ~/.config/mgem/settings.json; sleep 1.5
dark="$(grim -g "$((x + 20)),$((y + 40)) 1x1" -t ppm - | tail -c 3 | od -An -tx1)"
check "its colours follow the theme while it is open" "$([ "$light" != "$dark" ] && echo other)" other
check "and so does its paper" "$(grim -g "$((x + 300)),$((y + 300)) 1x1" -t ppm - | tail -c 3 | od -An -tu1 |
    awk '{ print ($1 + $2 + $3 < 300) }')" 1
echo '{}' > ~/.config/mgem/settings.json; sleep 1.5

rm /tmp/size
hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized" })' > /dev/null; sleep 1
enter 'stty size > /tmp/size'; until_so [ -s /tmp/size ]
read -r rows columns < /tmp/size
check "a larger window has more lines, and longer ones" "$((rows > 24 && columns > 80))" 1
grim /tmp/large.png
hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized" })' > /dev/null; sleep 1
enter 'stty size > /tmp/size'; sleep 0.5
check "and as many as before when it is small again" "$(cat /tmp/size)" "24 80"

enter 'sleep 1000 & exit'
until_so closed
check "the window goes with its shell" "$(windows)" 0

mgem-terminal bash >> /tmp/terminal.log 2>&1 &
program=$!
until_so opened; sleep 1.5
rm /tmp/shell; enter 'echo $$ > /tmp/shell; sleep 1000'; until_so [ -s /tmp/shell ]
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 1
check "a window with a running program asks before it closes" \
    "$(windows) $(gone "$(cat /tmp/shell)" || echo runs)" "2 runs"
type -k Escape; sleep 0.5
check "and stays when that is refused" "$(windows) $(gone "$(cat /tmp/shell)" || echo runs)" "1 runs"
place; point $((x + 15)) $((y + 14)); click; sleep 1.5; type -k Return
until_so gone "$(cat /tmp/shell)" && until_so gone "$program"
check "the shell goes with its window" $? 0

mgem-terminal /no/such/program > /dev/null 2>&1 &
until_so opened; sleep 1.5
check "a program that is not there is told of" "$(($(ink) > 300))" 1
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null
until_so closed
check "and that window can be closed" "$(windows)" 0

mgem-terminal bash > /dev/null 2>&1 &
until_so opened; sleep 1.5
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; until_so closed
check "a shell that waits for a command is not asked about" "$(windows)" 0

# What a program was given, whatever is in it, by the command and by the one that starts the chosen terminal.
printf '#!/usr/bin/bash\n{ pwd; printf "[%%q]" "$@"; } > /tmp/got; sleep 2\n' > ~/tell; chmod +x ~/tell
given=(-e "a b" "" $'two\nlines' $'\x1f' --title=x 'ö"$HOME')
mgem-terminal --working-directory=/usr --title "One name" --app-id other.name -- ~/tell "${given[@]}" > /dev/null 2>&1 &
soon() { hyprctl -j clients | jq -e "any(.[]; .class == \"$1\" and .title == \"$2\")" > /dev/null; }
until_so soon other.name "One name"
check "it has the title and the name it was given" "$(hyprctl -j clients | jq -r '.[] | .class + " " + .title')" \
    "other.name One name"
until_so [ -s /tmp/got ]
check "a program gets its arguments and its folder" "$(cat /tmp/got)" "/usr
$(printf '[%q]' "${given[@]}")"
sleep 2.5; rm /tmp/got
mkdir -p ~/.config; echo mgem-terminal.desktop > ~/.config/xdg-terminals.list
XDG_CURRENT_DESKTOP=MGEM:Hyprland xdg-terminal-exec --dir=/usr --title="By others" --app-id=third.name -- \
    ~/tell "${given[@]}" > /dev/null 2>&1 &
until_so soon third.name "By others"
check "the same through xdg-terminal-exec" "$? $(until_so [ -s /tmp/got ]; cat /tmp/got)" "0 /usr
$(printf '[%q]' "${given[@]}")"
sleep 2.5
rm ~/.config/xdg-terminals.list
check "it is the usual terminal" "$(XDG_CURRENT_DESKTOP=MGEM:Hyprland mgem terminal --print-id)" mgem-terminal.desktop
mgem-terminal --hold echo over > /dev/null 2>&1 &
until_so soon mgem-terminal "Terminal (ended)"
check "a window can stay when its program has ended" $? 0
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; until_so closed
check "and is then closed without a question" "$(windows)" 0
# What of a person's own is named as in the scripts that start it, and the limit for core files.
ulimit -S -c 1000
name=one option=two value=three file=four program=five XDG_CURRENT_DESKTOP=MGEM:Hyprland mgem terminal -- \
    bash -c 'echo $name $option $TERM_PROGRAM $value $file $program $(ulimit -S -c) > /tmp/own' > /dev/null 2>&1
check "a program gets the variables and limits of the person" "$(cat /tmp/own)" \
    "one two mgem-terminal three four five 1000"

# An update writes the files again while a program runs in the terminal, and then the terminal crashes.
cp -r /usr/share/mgem-terminal /tmp/app
sed 's#/usr/share/mgem-terminal#/tmp/app#' "$(command -v mgem-terminal)" > /tmp/started; chmod +x /tmp/started
/tmp/started sh -c 'echo $$ >> /tmp/runs; exec sleep 60' > /tmp/crash.log 2>&1 &
program=$!
until_so opened; sleep 11
echo "// Another line." >> /tmp/app/terminal.qml; sleep 3
check "an update does not end or start again what runs" \
    "$(wc -l < /tmp/runs) $(gone "$(tail -n 1 /tmp/runs)" || echo runs)" "1 runs"
kill -SEGV "$program"; until_so closed; sleep 2
check "nor does a crash start it again" "$(wc -l < /tmp/runs) $(windows)" "1 0"

rm -f /tmp/ran
QT_QUICK_BACKEND=software timeout 10 mgem-terminal sh -c 'echo > /tmp/ran' > /tmp/undrawn.log 2>&1
check "where it cannot be drawn it says so, and runs nothing" \
    "$? $(ls /tmp/ran 2> /dev/null) $(grep -c 'cannot be drawn' /tmp/undrawn.log)" "255  1"

# With one of its parts missing.
mkdir /tmp/broken; sed 's/import Mgem.Terminal/&Gone/' /tmp/app/terminal.qml > /tmp/broken/terminal.qml
sed 's#/usr/share/mgem-terminal#/tmp/broken#' "$(command -v mgem-terminal)" > /tmp/broken/mgem-terminal
chmod +x /tmp/broken/mgem-terminal
other() { hyprctl -j clients | jq -e 'any(.[]; .class == "kitty")' > /dev/null; }
PATH="/tmp/broken:$PATH" XDG_CURRENT_DESKTOP=MGEM:Hyprland mgem terminal > /tmp/broken/log 2>&1 &
until_so other
check "when it cannot start another terminal opens" "$? $(windows)" "0 0"
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 1
PATH="/tmp/broken:$PATH" XDG_CURRENT_DESKTOP=MGEM:Hyprland mgem terminal -- \
    sh -c 'echo x >> /tmp/once; exit 3' > /dev/null 2>&1
check "and runs what was given, once" "$(cat /tmp/once)" x

check "an option that is none is told of" "$(mgem-terminal --nothing 2>&1 | grep -c 'no option --nothing')" 1

# The graphics driver and the fonts keep memory to the end, which a build with sanitizers would call leaks.
export ASAN_OPTIONS=detect_leaks=0
for test in "$@"; do
    "$test" > /tmp/item.log 2>&1; check "what is drawn is right ($test)" $? 0
    grep -A3 -E 'FAIL!|ERROR: |runtime error' /tmp/item.log
    for scale in 1.25 1.5 1.6 2; do
        QT_SCALE_FACTOR=$scale "$test" lettersAreAsStrongAsThoseOfWindows > /tmp/item.log 2>&1
        check "letters are as strong as those of the windows at $scale ($test)" $? 0
        grep -A3 -E 'FAIL!|ERROR: |runtime error' /tmp/item.log
    done
done
# Qt complains itself of the order in which two windows pass on the text input.
check "nothing complained" \
    "$(grep -E 'WARN|ERROR|rror:' /tmp/terminal.log | grep -v -i -e locale -e wayland.textinput)" ""
exit "$failed"
