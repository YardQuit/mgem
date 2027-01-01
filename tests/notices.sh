#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the notices of programs in a real MGEM session, with a made-up program that sends them:
#   notices.sh shown     what comes on the screen, its buttons, what is told to the program, and where the bell's zone
#                        puts it
#   notices.sh time      how long it stays, and that it takes neither the keyboard nor the room of windows
#   notices.sh bell      the bell in the menu bar, its menu, Not disturbed, and the bell left out
#   notices.sh window    the Notices window: reading, searching, deleting, and what becomes of a program's notices
#   notices.sh lock      a locked screen, and a question for a password
#   notices.sh reload    a new start of the shell, a damaged file, and another program that takes the notices
#   notices.sh hostile   a flood, and texts and pictures that lie
#   notices.sh heavy     a program that says all it can, and what is left behind
# What the helper does by itself is tested in helpers/cmd/mgem-keep-notices.
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click", "type" and "outer". Needs "helpers/build.sh dist/helpers" first.
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ -x /usr/libexec/mgem-keep-notices ] || { echo "FAIL there is no mgem-keep-notices"; exit 1; }
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
settings=~/.config/mgem/settings.json
store=~/.local/state/mgem/notices.json

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-notices-$1.png" 2> /dev/null; }
running() {
    for process in /proc/[0-9]*; do
        if { tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null | grep -q "$1"; then echo "${process#/proc/}"; fi
    done
}
shell() { running '^quickshell.*apps/shell.qml'; }
helper() { running '^/usr/libexec/mgem-keep-notices'; }
# The bus of the session, which the test itself does not know.
export "$(tr '\0' '\n' < "/proc/$(shell)/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=')"
notifier() { timeout 60 python3 -I /mgem/tests/made_up_notifier.py "$@"; }
send() { notifier send "$@"; sleep 0.6; }
# Sends one with a program that stays, and writes what that is told to /tmp/told.
staying() { python3 -I /mgem/tests/made_up_notifier.py send stay=50 "$@" > /tmp/told & sleep 1.2; }
told() { sleep 0.4; tail -n +2 /tmp/told | tr '\n' '|'; }
shows() { hyprctl -j layers | grep -c '"namespace": "mgem-notices"'; }
# The colour at a place, as "r g b".
colour() { grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | tr -s ' ' | sed 's/^ //'; }
# How many notices are on the screen, by the paper down a line that nothing is written on. The desk is green.
cards() {
    grim -t ppm -g "905,29 1x690" - | tail -c 2070 | od -An -v -tu1 -w3 | awk '
        { paper = $1 > 240; if (paper && !before) runs++; before = paper } END { print runs + 0 }'
}
# The file is not written more often than each other second.
titles() { sleep 2.2; jq -r "[.notices[] | ${1:-.title}] | join(\" \")" "$store"; }
answers() { quickshell ipc --path /usr/share/mgem/apps/shell.qml call notices "$@" 2> /dev/null | tail -n 1; }
# The middle of the bell: of the first thing that is drawn right of the middle of the bar.
bell() {
    grim -t ppm -g "640,3 600x20" - | python3 -Ic '
import sys
data = sys.stdin.buffer.read()[-600 * 20 * 3:]
inked = [x for x in range(600) if min(data[(y * 600 + x) * 3 + 1] for y in range(20)) < 128]
print(640 + inked[0] + 8)'
}

# Hyprland tells of itself at first, over the place of the notices.
hyprctl dismissnotify > /dev/null; sleep 0.5
case "${1:-}" in
shown)
    staying name=Mail title="3 new letters" text="The last one is from Anna: <b>Dinner</b> on Friday?" "actions=default:,open:Open,read:Mark as read"
    check "it is on the screen" "$(shows) $(cards)" "1 1"
    picture shown
    # Its button "Mark as read".
    point 1090 146; click
    check "a button is told to the program" "$(told)" "ActionInvoked 1 read|Closed 1 2|"
    check "and the notice is gone from the screen" "$(shows)" 0
    check "it is read, and kept" "$(titles '.title, .unread')" "3 new letters false"
    kill %1; staying name=Mail title=Another actions=default:
    point 1100 70; click
    check "a click is what the program calls default" "$(told)" "ActionInvoked 2 default|Closed 2 2|"
    kill %1; staying name=Mail title=Away
    point 1251 57; click
    check "the cross puts it away" "$(told) $(shows)" "Closed 3 2| 0"
    kill %1; staying name=Player title=Song resident=yes actions=next:Next
    check "one is on the screen" "$(cards)" 1
    send name=Player title=Other replaces=4 > /tmp/number
    check "another text takes its place" "$(cat /tmp/number) $(cards) $(titles | cut -d' ' -f1)" "4 1 Other"
    notifier close 4; sleep 0.5
    check "the program takes it back" "$(shows)" 0
    check "but it can still be read" "$(titles '.title, .unread' | cut -d' ' -f1,2)" "Other true"
    for i in 1 2 3 4 5 6; do notifier send "name=Program $i" "title=Notice $i" > /dev/null; done; sleep 0.6
    check "four at most" "$(cards)" 4
    picture four
    # Where the bell is, with a window under the place of the notices at each side.
    hyprctl eval "hl.exec_cmd('kitty --title one sh -c \"sleep 100\"')" > /dev/null; sleep 1
    hyprctl eval "hl.exec_cmd('kitty --title two sh -c \"sleep 100\"')" > /dev/null; sleep 1
    mgem mode grid; sleep 1
    point 1251 57; click
    for i in 1 2 3 4 5; do click; done; sleep 0.5
    notifier send name=Power title=Battery urgency=2 > /dev/null; sleep 0.8
    for zone in left centre right hidden left; do
        echo "{\"barParts\": [{\"name\": \"notices\", \"zone\": \"$zone\"}]}" > $settings; sleep 1.2
        read -r x width < <(hyprctl -j layers | jq -r '[.[].levels[][] | select(.namespace == "mgem-notices")]
            | "\(.[0].x) \(.[0].w)"')
        case $zone in
            left) check "at the left for a bell there" "$x $(colour 20 50)" "0 250 250 250"; other=1100 ;;
            centre) check "in the middle for a bell there" "$((x + width / 2)) $(colour 468 50)" "640 250 250 250"; other=100 ;;
            *) check "at the right for a bell $([ $zone = right ] && echo there || echo not shown)" \
                "$((x + width)) $(colour 1260 50)" "1280 250 250 250"; other=100 ;;
        esac
        picture "place-$zone"
    done
    # The window at the left goes on below the notice, within its window's width.
    point 900 500; click; point 100 600; click; sleep 0.3
    check "a click below them reaches what is there" "$(hyprctl -j activewindow | jq '.at[0] < 300')" true ;;
time)
    hyprctl eval "hl.exec_cmd('kitty sh -c \"cat > /tmp/typed\"')" > /dev/null; sleep 1.5
    before="$(hyprctl -j clients | jq -c '[.[] | .at, .size]')"
    type "a"; send name=Mail title=Short wait=3000 > /dev/null; type "b" -k Return
    check "what is typed goes to the window in use" "$(cat /tmp/typed)" ab
    check "windows stay as they are" "$(hyprctl -j clients | jq -c '[.[] | .at, .size]')" "$before"
    kill "$(running '^kitty')"; sleep 0.5
    send name=Power title=Battery urgency=2 > /dev/null
    check "both are there" "$(cards)" 2
    point 1100 160; outer pointer move 5 5; sleep 4
    check "they stay while the pointer is on them" "$(cards)" 2
    point 300 500; sleep 4
    check "one goes by itself, and the critical one stays" "$(cards) $(shows)" "1 1"
    check "both are unread" "$(titles .unread)" "true true"
    point 1251 57; click; sleep 0.3
    send name=Player title=Song transient=yes > /dev/null
    check "one that is not to be kept is shown" "$(cards) $(titles)" "1 Battery Short"
    hyprctl eval "hl.exec_cmd('kitty -o background=#204060')" > /dev/null; sleep 1.5
    hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "fullscreen" })' > /dev/null; sleep 1
    send name=Mail title=Under > /dev/null
    check "a window that fills the screen is over it" "$(colour 1100 60)" "$(colour 700 60)"
    send name=Power title=Over urgency=2 > /dev/null
    picture full
    check "but not over a critical one" "$([ "$(colour 905 60)" != "$(colour 700 60)" ] && echo seen)" seen ;;
bell)
    x="$(bell)"
    plain="$(grim -t ppm -g "$((x - 12)),2 26x23" - | md5sum)"
    send name=Mail title="3 new letters" > /dev/null
    dotted="$(grim -t ppm -g "$((x - 12)),2 26x23" - | md5sum)"
    check "it has a dot with something unread" "$([ "$plain" != "$dotted" ] && echo yes)" yes
    send name=Discord title="Anna wrote" > /dev/null
    sleep 8
    check "the notices have gone" "$(shows)" 0
    point "$x" 14; click; sleep 0.4; picture bell
    check "a menu hangs from it" "$(colour $((x + 60)) 180)" "$(colour 640 14)"
    send name=Later title="One more" > /dev/null
    check "and stays when another notice comes" "$(colour $((x + 60)) 180)" "$(colour 640 14)"
    point 600 400; click; sleep 8
    point "$x" 14; click; sleep 0.4
    type -k Down -k Return
    check "Not disturbed is on" "$(jq .notDisturbed $settings)" true
    send name=Mail title=Quiet > /dev/null
    check "nothing comes then" "$(shows)" 0
    send name=Power title=Battery urgency=2 > /dev/null
    check "but what is critical" "$(shows)" 1
    point 1251 57; click
    check "all are kept" "$(titles .title)" "Battery Quiet One more Anna wrote 3 new letters"
    point "$x" 14; click; sleep 0.4
    # After Not disturbed and four unread ones.
    type -k Down -k Down -k Down -k Down -k Down -k Down -k Return; sleep 0.5
    check "all are read" "$(titles .unread)" "false false false false false"
    check "and the dot is gone" "$(point 600 400; sleep 0.5; grim -t ppm -g "$((x - 12)),2 26x23" - | md5sum)" "$plain"
    point "$x" 14; click; type "all" -k Return; sleep 2.5
    check "the window opens" "$(hyprctl -j clients | jq -r '.[].class')" mgem-notices
    echo '{"barHidden": "notices"}' > $settings; sleep 1
    check "the bell can be left out" "$([ "$(bell)" -gt "$((x + 10))" ] && echo yes)" yes
    send name=Mail title=Still > /dev/null
    check "notices come all the same" "$(shows)" 1 ;;
window)
    for title in One Two Three; do notifier send name=Mail "title=$title" > /dev/null; done
    staying name=Discord title="Anna wrote" text="Dinner on Friday?" "actions=default:,reply:Answer"
    sleep 8
    hyprctl eval "hl.exec_cmd('mgem-notices 4')" > /dev/null; sleep 3
    check "it opens with the one asked for, which is read" "$(titles .unread)" "false true true true"
    picture window
    type -k Return
    check "Return does what a click does" "$(told)" "ActionInvoked 4 default|Closed 4 2|"
    type -k Down -k Delete; sleep 0.6
    check "one is deleted" "$(titles)" "Anna wrote Two One"
    check "and the next is read" "$(titles .unread)" "false false true"
    hyprctl eval "hl.exec_cmd('mgem-notices 1')" > /dev/null; sleep 1.5
    check "a second start goes to the window that is there" "$(hyprctl -j clients | jq length) $(titles .unread)" "1 false false false"
    wtype -M ctrl f -m ctrl; type "friday" -k Down; sleep 0.4; picture search
    type -k Escape
    check "Escape ends the search" "$(hyprctl -j clients | jq length)" 1
    mark() { jq -n --arg show "$1" '{notices: [{name: "Mail", show: $show}]}' > $settings; sleep 0.8; }
    mark keep; send name=Mail title=Kept > /dev/null
    check "of one program they are only kept" "$(shows) $(titles | cut -d' ' -f1)" "0 Kept"
    mark never
    check "of one they are not even kept" "$(send name=Mail title=Never) $(titles | cut -d' ' -f1)" "6 Kept"
    echo '{}' > $settings
    kill "$(helper)"; kill -STOP "$(shell)"; sleep 0.5
    check "nothing is lost with the shell away" "$(titles | cut -d' ' -f1)" Kept
    kill -CONT "$(shell)" ;;
lock)
    . /mgem/tests/made_up_system.sh; sleep 2.5
    send name=Mail title=Before > /dev/null
    check "one is there" "$(shows)" 1
    echo "Set the clock" > "$state/ask"; sleep 1.5
    check "a question for a password hides it" "$(shows)" 0
    type "open sesame" -k Return; sleep 0.5
    # A lock screen that is made up, as the real one opens only for a password.
    mkdir /tmp/key; printf '#!/bin/bash\n[[ "$*" == *lock.qml ]] || exec /usr/bin/quickshell "$@"\nsleep 7\nexit 10\n' > /tmp/key/quickshell
    chmod +x /tmp/key/quickshell; PATH="/tmp/key:$PATH" /mgem/bin/mgem-lock & sleep 1
    check "nor is it there on a locked screen" "$(shows)" 0
    send name=Mail title=Secret text="Nobody is to see this" > /dev/null
    send name=Power title=Battery urgency=2 > /dev/null
    check "nothing comes while it is locked" "$(shows)" 0
    picture locked
    wait $!; sleep 1
    check "only what is critical is there after it" "$(shows) $(cards)" "1 1"
    check "and all are kept" "$(titles)" "Battery Secret Before"
    # The real one: what is seen does not change with a notice.
    mgem-lock wait 5; sleep 1.5
    grim -t ppm -g "880,40 400x300" /tmp/one
    send name=Mail title=Secret text="Nobody is to see this" > /dev/null
    grim -t ppm -g "880,40 400x300" /tmp/two; picture reallylocked
    check "nothing is seen on the real one" "$(cmp /tmp/one /tmp/two && echo same)" same ;;
reload)
    staying name=Mail title=Letter actions=default:
    send name=Power title=Battery urgency=2 > /dev/null
    old="$(shell)"
    mgem reload; sleep 2.5
    check "the shell is new" "$([ "$(shell)" != "$old" ] && echo yes)" yes
    check "nothing is lost" "$(titles) $(titles .unread)" "Battery Letter true true"
    check "what is critical is back" "$(shows) $(cards)" "1 1"
    check "and numbers go on" "$(send name=Mail title=After)" 3
    check "a program from before is still asked" "$(answers ask '{"do": "act", "id": 1, "rev": 0, "action": 0}'; told)" "ok
ActionInvoked 1 default|Closed 1 2|"
    check "the file is only for its owner" "$(stat -c %a "$store")" 600
    before="$(helper)"; kill -9 "$before"; sleep 2.5
    check "the helper comes back" "$([ -n "$(helper)" ] && [ "$(helper)" != "$before" ] && titles | wc -w)" 3
    kill "$(running 'bin/mgem-shell')"; kill "$(shell)"; sleep 0.8
    check "without the shell nobody takes them" "$(helper | wc -l) $(notifier send title=x)" "0 org.freedesktop.DBus.Error.ServiceUnknown"
    head -c 300 "$store" > /tmp/half; cat /tmp/half > "$store"
    notifier name 9 > /tmp/came & sleep 0.5
    mgem-shell > /tmp/shell.log 2>&1 & sleep 3
    check "another program can have them" "$(answers serving) $(send title=x)" "no 1"
    check "and the file is left alone" "$(cmp /tmp/half "$store" && echo same)" same
    sleep 6.5
    check "when it is gone they are ours" "$(answers serving)" yes
    check "a damaged file is told of" "$(grep -c 'cannot be read, and are begun anew' /tmp/shell.log)" 1
    send name=Mail title=New > /dev/null
    check "and begun anew" "$(titles)" New
    check "what notices say is in no log" "$(cat /tmp/shell.log /tmp/hyprland.log | grep -c 'Battery\|Letter')" 0 ;;
hostile)
    old="$(shell)"
    mkfifo /tmp/pipe.png
    begun="$(date +%s%3N)"
    taken="$(notifier flood 3000)"
    took=$(($(date +%s%3N) - begun))
    echo "$taken were taken in $took ms"
    # 100 at once, and 20 in each second.
    check "most of a flood is refused" "$([ "$taken" -le $((101 + took / 50)) ] && echo yes)" yes
    check "few are on the screen" "$([ "$(cards)" -le 4 ] && echo yes)" yes
    begun="$(date +%s%3N)"; quickshell ipc --path /usr/share/mgem/apps/shell.qml call mode get > /dev/null
    check "the shell answers" "$([ $(($(date +%s%3N) - begun)) -lt 500 ] && echo "at once")" "at once"
    sleep 8
    said="$(notifier hostile | tr '\n' ' ')"; sleep 1; picture hostile
    check "what is no notice, or too large, is refused" "$(sed 's/[0-9]\+/N/g' <<< "$said")" \
        "N org.freedesktop.DBus.Error.LimitsExceeded N org.freedesktop.DBus.Error.InvalidArgs org.freedesktop.DBus.Error.InvalidArgs "
    sleep 9
    check "the shell and its helper are the same" "$(shell) $(helper | wc -l)" "$old 1"
    check "the file is small" "$([ "$(stat -c %s "$store")" -le 1100000 ] && echo yes)" yes
    check "no odd path was read" "$(jq '[.notices[] | select(.name == "Paths" and .picture != "")] | length' "$store")" 0
    check "one after it is shown" "$(send name=Mail title=Calm path=/mgem/tests/icon.svg > /dev/null; shows)" 1
    hyprctl eval "hl.exec_cmd('mgem-notices')" > /dev/null; sleep 3; picture hostilewindow
    check "the window opens" "$(hyprctl -j clients | jq -r '.[].class')" mgem-notices ;;
heavy)
    old="$(shell) $(helper)"
    notifier heavy 15 & sleep 7
    begun="$(date +%s%3N)"; answers serving > /dev/null
    check "the shell answers meanwhile" "$([ $(($(date +%s%3N) - begun)) -lt 500 ] && echo "at once")" "at once"
    wait $!; sleep 1
    check "the shell and its helper are the same" "$(shell) $(helper)" "$old"
    sleep 8
    check "one after it is shown" "$(send name=Mail title=Calm > /dev/null; shows)" 1
    point 1251 57; click; sleep 0.5

    pictures=~/.cache/mgem/notices
    number="$(send name=Mail title=Face path=/mgem/tests/icon.svg)"
    # Another program makes the picture, which can take seconds on a busy computer.
    for _ in $(seq 100); do [ "$(jq -r '.notices[0].picture' "$store")" ] && break; sleep 0.1; done
    file="$(jq -r '.notices[0].picture' "$store")"
    check "it has a picture" "$([ -n "$file" ] && ls "$pictures" | grep -cxF "$file")" 1
    answers ask "{\"do\": \"delete\", \"id\": $number, \"rev\": 0}" > /dev/null; sleep 0.5
    check "which goes with it" "$(ls "$pictures" | grep -cxF "$file")" 0

    front() { hyprctl -j getoption misc:focus_on_activate | jq -c 'del(.option, .set)'; }
    usual="$(front)"
    staying name=Mail title=Letter actions=default:
    answers ask "{\"do\": \"act\", \"id\": $(head -n 1 /tmp/told), \"rev\": 0, \"action\": 0}" > /dev/null; sleep 0.3
    check "a program may come to the front" "$([ "$(front)" != "$usual" ] && echo yes)" yes
    kill -9 "$(shell)"; sleep 2.5
    check "and no longer, though the shell has ended" "$(front)" "$usual" ;;
*) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
kill $(jobs -p) 2> /dev/null
exit "$failed"
