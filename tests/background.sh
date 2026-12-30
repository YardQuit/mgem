#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the icons of background programs in the menu bar in a real MGEM session, with made-up programs:
#   background.sh use       clicks and menus
#   background.sh list      the list behind the arrow, and one that wants attention
#   background.sh change    a menu that changes while it is open, and a program that ends then
#   background.sh places    what the settings leave out, and room for the menus of a program
#   background.sh beside    another desktop's service for such icons, and a new start of the shell
#   background.sh hostile   programs that say far too much, or nothing, while a password is asked for
#   background.sh asked     no menu while a password is asked for or the screen is locked, and none long after a click
#   background.sh helper    background.py ends, hangs, or ends each time
#   background.sh hangs     that it hangs is seen without a click
# tests/background_helper.py checks background.py by itself.
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click", "type" and "outer".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This starts made-up programs, so it runs only in the container." >&2; exit 2; }
settings=~/.config/mgem/settings.json

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-background-$1.png" 2> /dev/null; }
# Starts a made-up program. What is asked of it is written to /tmp/ and its name.
made() {
    local name="$1"; shift
    hyprctl eval "hl.exec_cmd('exec python3 -I /mgem/tests/made_up_background.py $name /tmp/$name $*')" > /dev/null
    sleep 0.5
}
asked() { sleep 0.4; tr '\n' '|' < "/tmp/$1" 2> /dev/null; rm -f "/tmp/$1"; }
# Prints the middle of each icon left of the bell for notices, the arrow among them.
icons() {
    sleep "${1:-0.6}"
    grim -t ppm -g "560,3 430x20" - | python3 -Ic '
import sys
data = sys.stdin.buffer.read()[-430 * 20 * 3:]
inked = [min(data[(y * 430 + x) * 3 + 1] for y in range(20)) < 128 for x in range(430)]
groups = []
for x in filter(inked.__getitem__, range(430)):
    if groups and x - groups[-1][1] < 6:
        groups[-1][1] = x
    else:
        groups.append([x, x])
print(*(560 + (first + last) // 2 for first, last in groups))'
}
count() { icons "$@" | wc -w; }
# Tells whether a menu hangs from the bar at the middle $1.
open_at() {
    sleep 0.4
    grim -t ppm -g "$1,60 1x1" - | tail -c 3 | od -An -tu1 | { read -r r g b; [ "$r$g$b" = 250250250 ] && echo open || echo closed; }
}
# Prints the numbers of the processes whose command has this in it.
running() {
    for process in /proc/[0-9]*; do
        if { tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null | grep -q "$1"; then
            echo "${process#/proc/}"
        fi
    done
}
shell() { running '^quickshell.*apps/shell.qml'; }
# How long the bar takes to open a menu, in tenths of a second, or "never".
answers() {
    point 30 14; click
    for tenth in $(seq 0 30); do
        if [ "$(grim -t ppm -g "9,14 1x1" - | tail -c 1 | od -An -tu1 | tr -d ' ')" -lt 60 ]; then
            click; [ "$tenth" -lt 10 ] && echo "at once" || echo "$tenth"; return
        fi
        sleep 0.1
    done
    echo never
}

# Whether the shell answers within half a second, or how many milliseconds it took.
replies() {
    local begun took
    begun="$(date +%s%N)"
    timeout 10 quickshell ipc --path /usr/share/mgem/apps/shell.qml call mode get > /dev/null
    took=$((($(date +%s%N) - begun) / 1000000))
    [ "$took" -lt 500 ] && echo "at once" || echo "$took"
}

case "${1:-}" in
use)
    check "nothing runs, nothing is there" "$(count)" 0
    made talker picture=face title=Talker
    read -r x < <(icons 1)
    point "$x" 14; click
    check "the left button does what the program does" "$(asked talker)" "Activate 0 0|"
    outer pointer click middle
    check "the middle one is passed on" "$(asked talker)" "SecondaryActivate 0 0|"
    outer pointer scroll 15 0
    check "and so is the wheel" "$(asked talker | grep -c 'Scroll.*vertical')" 1
    click right
    check "the right one opens its menu" "$(open_at "$x")" open
    picture menu
    click right
    check "and closes it" "$(open_at "$x")" closed
    click right; sleep 0.6; type -k Down -k Return
    check "an item is chosen" "$(asked talker)" "Event 1|"
    check "which closes the menu" "$(open_at "$x")" closed
    # Grey items and lines are passed over: Open, Ticked, More.
    click right; sleep 0.6; type -k Down -k Down -k Down -k Right; sleep 0.3; picture inner
    type -k Down -k Down -k Return
    check "one in a menu in the menu" "$(asked talker)" "Event 6|"
    click right; sleep 0.6; type -k Down -k Down -k Down -k Right; sleep 0.3; type -k Left; sleep 0.3
    type -k Down -k Return
    check "Left leads back" "$(asked talker)" "Event 1|"
    click right; sleep 0.5; point 300 600; click
    check "a click elsewhere closes it" "$(open_at "$x")" closed
    made onlymenu picture=rings title=Only onlymenu=yes
    read -r x _ < <(icons 1)
    point "$x" 14; click
    check "one that has only a menu opens it with the left button" "$(open_at "$x") $(asked onlymenu)" "open "
    type -k Escape
    made idle picture=key title=Idle idle=yes
    read -r x _ < <(icons 1)
    point "$x" 14; click; sleep 0.4
    check "so does one that does not know what the left button asks for" "$(open_at "$x")" open
    type -k Escape
    check "Desk opens as before" "$(answers)" "at once" ;;
list)
    made talker picture=face title=Talker; made onlymenu picture=rings title=Only onlymenu=yes
    # This one has its icon in a folder of its own.
    mkdir -p ~/own && python3 -I /mgem/tests/made_up_background.py x /dev/null picture=wheel "draw=$HOME/own/wheel_mono.png"
    made three picture=key title=Keys; made four icon=wheel_mono "folder=$HOME/own" title=Wheel
    check "four are shown" "$(count 1)" 4
    check "each picture is kept once, also one in a folder of its own" "$(find ~/.cache/mgem/background -name '*.png' | wc -l)" 4
    made five picture=plane title=Plane; made quiet title=Quiet status=Passive
    check "the rest is behind an arrow" "$(count 1)" 5
    read -r x _ < <(icons)
    point "$x" 14; click; sleep 0.4; picture list
    type -k Down -k Return
    first="$(cat /tmp/{talker,onlymenu,three,four,five,quiet} 2> /dev/null)"
    check "one in the list does what it does" "$first" "Activate 0 0"
    click; sleep 0.4; type -k Down -k Right; sleep 0.6; picture listmenu; type -k Down -k Down -k Return
    check "and has its menu there" "$(sleep 0.4; cat /tmp/{talker,onlymenu,three,four,five,quiet} 2> /dev/null | tail -1)" "Event 1"
    type -k Escape
    made urgent title=Urgent status=NeedsAttention picture=face
    echo '{"background": [{"name": "python urgent", "place": "list"}]}' > $settings
    read -r x _ < <(icons 1); point "$x" 14; click; sleep 0.4; picture attention ;;
change)
    # Hyprland's own notices are over the menu at first.
    made swapped picture=face menu=swapped title=Swapped; sleep 9
    read -r x < <(icons 1)
    point "$x" 14; click right; sleep 0.4
    # On the first line, "Safe".
    point "$x" 46; sleep 0.3
    before="$(grim -g "$((x - 100)),29 200x80" -t ppm - | md5sum)"
    touch /tmp/swapped.go; sleep 1
    check "no line changes while the pointer is in the menu" "$(grim -g "$((x - 100)),29 200x80" -t ppm - | md5sum)" "$before"
    click
    check "a click goes to the line that was seen" "$(asked swapped)" "Event 2|"
    point "$x" 14; click right
    before="$(open_at "$x")"
    kill "$(running '^python3.*made_up_background.py')"
    check "a menu goes with its program" "$before $(sleep 0.5; open_at "$x")" "open closed" ;;
places)
    for name in a b c; do made "$name" picture=rings "title=$name"; done
    check "three are there" "$(count 1)" 3
    echo '{"background": [{"name": "python a", "place": "list"}, {"name": "python b", "place": "hidden"}]}' > $settings
    check "one is behind the arrow and one is nowhere" "$(count 1)" 2
    sleep 2
    check "the Control Panel can tell of all" "$(jq -r '[.[].key] | sort | join(" ")' ~/.local/state/mgem/background.json)" "python a python b python c"
    echo '{"barHidden": "background"}' > $settings
    check "all can be left out" "$(count 1)" 0
    echo '{}' > $settings
    check "and are back at once" "$(count 1)" 3
    # Puts the first one there. The others are hidden.
    hide() {
        jq -n --arg place "$1" '{background: [{name: "python a", place: $place}, {name: "python b", place: "hidden"},
            {name: "python c", place: "hidden"}]}' > $settings
    }
    hide bar
    alone="$(icons 1)"
    check "one alone is there" "$(wc -w <<< "$alone")" 1
    hide hidden
    check "and gone" "$(count 1)" 0
    hide bar
    check "and back in its place" "$(icons 1)" "$alone"
    hide list
    check "and the arrow alone" "$(icons 1)" "$alone"
    echo '{}' > $settings
    hyprctl eval 'hl.exec_cmd("mgem-control")' > /dev/null; sleep 3; picture control ;;
beside)
    kill "$(shell)"; sleep 0.5
    made other watcher=yes title=Theirs picture=key; sleep 1
    hyprctl eval 'hl.exec_cmd("mgem-shell")' > /dev/null; sleep 2.5
    check "icons are heard of from another's service" "$(count)" 1
    kill "$(running '^python3.*made_up')"
    made mine picture=face title=Mine
    check "when that is gone, ours is there" "$(count 1)" 1
    kill -9 "$(shell)"; sleep 4
    check "a new start of the shell finds the programs again" "$(count)" 1 ;;
hostile)
    # The shell that it starts needs the bus of the session, which the test itself does not know.
    export "$(tr '\0' '\n' < "/proc/$(shell)/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=')"
    . /mgem/tests/made_up_system.sh; sleep 2.5
    ask() { echo "$1" > "$state/ask"; sleep 1.2; }
    before="$(shell)"
    made silent picture=rings menu=silent "title=$(printf 'x%.0s' $(seq 3000))"
    made huge picture=key menu=huge title=Huge
    made wide picture=face menu=wide title=Wide
    check "all are there" "$(count 1)" 3
    for x in $(icons); do
        point "$x" 14; click right; sleep 1.2; picture "hostile-$x"
        check "a menu opens at $x" "$(open_at "$x")" open
        click right
    done
    mkfifo ~/pipe.png
    made pipe "icon=pipe folder=$HOME" title=Pipe
    made liar picture=face sizes=false title=Liar
    made long long=20000000 changes=100
    made large side=4000 changes=200 title=Large
    made crowd icons=3000 title=Crowd
    made restless picture=plane menu=crowded changes=1 title=Restless
    made many picture=plane flood=60; sleep 3
    check "the bar answers" "$(answers)" "at once"
    check "the shell answers" "$(replies)" "at once"
    picture flood
    ask "Set the clock"
    type "open sesame" -k Return
    check "a password is asked for and taken" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock"
    check "the shell answers still" "$(replies)" "at once"
    check "and is still the same" "$(shell)" "$before"
    # A drawing in the icon theme that names a pipe, and an id that is another program's.
    kill $(running '^python3.*made_up_background.py'); sleep 0.5
    mkdir -p ~/.local/share/icons/hicolor/scalable/apps
    echo "<svg xmlns='http://www.w3.org/2000/svg' xmlns:xlink='http://www.w3.org/1999/xlink' width='4' height='4'><image
        xlink:href='$HOME/pipe.png' width='4' height='4'/></svg>" > ~/.local/share/icons/hicolor/scalable/apps/naming.svg
    made naming icon=naming title=Naming
    made steam title=Other
    made good picture=plane title=Good; sleep 1.5; picture themed
    # Near its upper edge a disc is black, and the frame around a letter is empty.
    edges="$(for x in $(icons); do grim -t ppm -g "$x,8 1x1" - | tail -c 1 | od -An -tu1 | tr -d ' '; done | paste -sd' ')"
    check "a picture is drawn after that, and the others have a letter" "$edges" "0 250 250"
    check "what was seen is kept within its limit" "$(jq 'length <= 64' ~/.local/state/mgem/background.json)" true ;;
asked)
    mkdir /tmp/slow && printf '#!/bin/sh\nsleep 3\n' > /tmp/slow/mgem-lock && chmod +x /tmp/slow/mgem-lock
    export "$(tr '\0' '\n' < "/proc/$(shell)/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=')" PATH="/tmp/slow:$PATH"
    . /mgem/tests/made_up_system.sh; sleep 2.5
    made late picture=face title=Late idle=yes late=1800
    read -r x _ < <(icons 1); point "$x" 14; click
    echo "Set the clock" > "$state/ask"; sleep 2.2
    check "no menu opens over a question for a password" "$(open_at "$x")" closed
    type "open sesame" -k Return
    check "which gets what is typed" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock"
    check "and the program nothing" "$(asked late)" ""
    kill "$(running '^python3.*made_up_background.py late')"
    made slow picture=face title=Slow idle=yes late=900
    read -r x _ < <(icons 1); point "$x" 14; click; sleep 1.2
    check "nor one long after the click" "$(open_at "$x")" closed
    click
    check "the next click opens it" "$(open_at "$x")" open
    echo "Set the clock" > "$state/ask"
    for _ in $(seq 40); do hyprctl -j layers | grep -q '"mgem-password"' && break; sleep 0.02; done
    wtype -k Down -k Return; sleep 0.8
    check "one that is open is closed by the question" "$(open_at "$x") $(asked slow)" "closed "
    type "open sesame" -k Return
    check "which gets what is typed then" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock"
    # "Lock screen", by a program that takes three seconds for it.
    point 30 14; click; type "l" -k Return
    point "$x" 14; click
    check "no menu opens while the screen is being locked" "$(open_at "$x")" closed
    sleep 2.5; click
    check "but afterwards" "$(open_at "$x")" open
    # The key starts mgem-lock without the shell. The lock screen itself is made up, as nothing can be seen under a real one.
    mkdir /tmp/key; printf '#!/bin/bash\n[[ "$*" == *lock.qml ]] || exec /usr/bin/quickshell "$@"\nsleep 1.6\nexit 10\n' > /tmp/key/quickshell
    chmod +x /tmp/key/quickshell; PATH="/tmp/key:$PATH" /mgem/bin/mgem-lock & sleep 0.5
    check "the key that locks the screen closes one too" "$(open_at "$x")" closed; wait $! ;;
hangs)
    helper() { running 'Background/background.py'; }
    export "$(tr '\0' '\n' < "/proc/$(shell)/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=')"
    # The shell gets a clock on which the next minute begins in twelve seconds.
    export CLOCK_AHEAD=$((48 - 10#$(date +%S)))
    echo '#include <stdlib.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>
int clock_gettime(clockid_t id, struct timespec *now) {
    long done = syscall(SYS_clock_gettime, id, now);
    const char *ahead = getenv("CLOCK_AHEAD");
    if (id == CLOCK_REALTIME && ahead) now->tv_sec += atoi(ahead);
    return done;
}' | gcc -shared -fPIC -x c -o /tmp/clock.so - || exit 2
    kill "$(running 'bin/mgem-shell')"; kill "$(shell)"; sleep 0.5
    LD_PRELOAD=/tmp/clock.so mgem-shell > /tmp/shell.log 2>&1 &
    sleep 2.5
    made talker picture=face title=Talker
    before="$(helper)"
    kill -STOP "$before"
    sleep 6
    check "at rest it is not asked" "$(helper)" "$before"
    sleep 11
    check "with the next minute it is replaced" "$([ "$(helper)" != "$before" ] && echo yes)" yes
    check "and the program is there" "$(count 1)" 1 ;;
helper)
    helper() { running 'Background/background.py'; }
    before="$(shell)"
    made talker picture=face title=Talker
    check "a program is there" "$(count 1)" 1
    kill -9 "$(helper)"; sleep 0.5
    check "without the helper it is away" "$(count 0)" 0
    check "and the bar answers" "$(replies)" "at once"
    sleep 1.5
    check "it is back with a new one" "$(count 0)" 1
    kill -STOP "$(helper)"
    read -r x < <(icons 0); point "$x" 14; click
    check "one that hangs keeps nothing up" "$(replies) $(answers)" "at once at once"
    sleep 6
    check "and is replaced" "$(count 0)" 1
    point "$x" 14; click
    check "the program is reached again" "$(asked talker | grep -c Activate)" 1
    for _ in 1 2 3 4; do kill -9 "$(helper)"; sleep 1.8; done
    check "one that ends each time is given up" "$(helper | wc -l) $(count 0)" "0 0"
    check "the shell goes on" "$(shell) $(replies)" "$before at once" ;;
*) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
