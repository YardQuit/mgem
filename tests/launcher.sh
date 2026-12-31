#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the programs and how they are started. The parts:
#   launcher.sh entries what is read from .desktop files, in "dev run"
#   launcher.sh box     the box to type in, in a session
#   launcher.sh window  the window, and opening with one click, in a session
#   launcher.sh hostile pictures that are made to stop or end what draws them, in a session
#   launcher.sh pictures how the pictures of many programs are read, in a session
#   launcher.sh sharp    a picture on a screen of scale 2, in a session
#   launcher.sh reading  icons that hang what reads them, damaged files and what a run costs, in the image of a session
# A session is one on a screen of 1280 x 720 at scale 1, started by "dev session", which gives
# it "point", "click", "double" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
shown() { hyprctl -j layers | grep -c '"namespace": "mgem-launcher"'; }

entry() { # path, further lines
    mkdir -p "$(dirname "$1")"
    printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=$(basename "$1" .desktop)" "${@:2}" > "$1"
}

entries() {
    local work own system; work="$(mktemp -d)"
    own="$work/own/applications" system="$work/a folder/applications"
    entry "$system/plain.desktop" "Exec=true"
    entry "$system/kde.desktop" "OnlyShowIn=KDE;"
    entry "$system/ours.desktop" "OnlyShowIn=GNOME;MGEM;"
    entry "$system/last.desktop" "OnlyShowIn=GNOME;Hyprland"
    entry "$system/not-here.desktop" "NotShowIn=KDE;MGEM;"
    entry "$system/elsewhere.desktop" "NotShowIn=KDE;"
    entry "$system/there.desktop" "TryExec=sh"
    entry "$system/gone.desktop" "TryExec=no-such-program"
    entry "$system/gone-path.desktop" "TryExec=/usr/bin/no such"
    entry "$system/kde/module.desktop" "OnlyShowIn=KDE;"
    entry "$system/action.desktop" "Exec=true" "[Desktop Action new]" "OnlyShowIn=KDE;"
    entry "$system/changed.desktop" "OnlyShowIn=KDE;"
    entry "$own/changed.desktop" "Exec=true"
    # Terminals. A server is one by its categories, but opens no window.
    entry "$system/term.desktop" "Categories=System;TerminalEmulator;"
    entry "$system/term-last.desktop" "Categories=System;TerminalEmulator"
    entry "$system/term é.desktop" "Categories=TerminalEmulator;"
    entry "$system/term+.desktop" "Categories=TerminalEmulator;"
    entry "$system/term-server.desktop" "Categories=TerminalEmulator;"
    entry "$system/term-like.desktop" "Categories=NoTerminalEmulator;"
    entry "$system/term-action.desktop" "Exec=true" "[Desktop Action new]" "Categories=TerminalEmulator;"
    entry "$system/term-changed.desktop" "Categories=TerminalEmulator;"
    entry "$own/term-changed.desktop" "Exec=true"
    mkdir "$work/a folder/xdg-terminal-exec"; echo "-term-server.desktop" > "$work/a folder/xdg-terminal-exec/xdg-terminals.list"
    entry "$system/term-line.desktop" "Categories=TerminalEmulator;"
    echo "-term-line.desktop" > "$work/a folder/xdg-terminal-exec/mgem-xdg-terminals.list"
    # Things that are no names.
    entry "$system/.desktop" "OnlyShowIn=KDE;"
    entry "$system/x"$'\n'"plain.desktop" "OnlyShowIn=KDE;"
    check "what is not for this desktop is left out" \
        "$(XDG_CURRENT_DESKTOP=MGEM:Hyprland XDG_DATA_HOME="$work/own" XDG_DATA_DIRS="$work/a folder:$work/none" \
            bash /mgem/qml/Mgem/Launcher/entries.sh | paste -sd' ')" "hide gone hide gone-path hide kde hide kde-module hide not-here terminal term terminal term-last"
    check "a computer without any is no fault" \
        "$(XDG_DATA_HOME="$work/none" XDG_DATA_DIRS="$work/none" bash /mgem/qml/Mgem/Launcher/entries.sh 2>&1)" ""
}

# Programs that write down that they were started.
programs() {
    local own=~/.local/share/applications
    mkdir -p ~/bin
    printf '#!/usr/bin/sh\necho "$0 $* ${QML_IMPORT_PATH-none} $PWD $(ulimit -c)" >> /tmp/started\n' | tee ~/bin/apple > ~/bin/banana
    chmod +x ~/bin/*
    entry "$own/apple.desktop" "Exec=$HOME/bin/apple --new %U" "GenericName=Fruit" "Path=/tmp"
    entry "$own/banana.desktop" "Exec=$HOME/bin/banana" "Terminal=true" "Icon=/mgem/tests/icon.svg"
    mkfifo /tmp/fifo; entry "$own/aardvark.desktop" "Exec=true" "Icon=/tmp/fifo"
    entry "$own/cherry.desktop" "Exec=$HOME/bin/banana" "OnlyShowIn=KDE;"
    sleep 1.5
}
started() { cat /tmp/started 2> /dev/null | sed "s|$HOME/bin/||" | paste -sd,; rm -f /tmp/started; }
settings() { echo "$1" > ~/.config/mgem/settings.json; sleep 1; }

box() {
    programs
    # A program that listens, behind the box.
    hyprctl eval "hl.dispatch(hl.dsp.exec_cmd('kitty sh -c \"cat > /tmp/typed\"'))" > /dev/null; sleep 1
    local before; before="$(date +%s%N)"
    mgem launch
    while [ "$(shown)" = 0 ] && [ $(($(date +%s%N) - before)) -lt 3000000000 ]; do sleep 0.02; done
    echo "The box took $((($(date +%s%N) - before) / 1000000)) ms"
    sleep 0.5; grim /mgem/.project/tools/check/tmp-launcher-all.png
    type "app"; grim /mgem/.project/tools/check/tmp-launcher.png
    type -k Return; sleep 0.5
    check "a program is started in its folder, as if MGEM had not started it" "$(started) $(shown)" "apple --new $QML_IMPORT_PATH /tmp $(ulimit -H -c) 0"
    mgem launch; sleep 0.5; type "banana" -k Return; sleep 1.2
    check "another in a terminal" "$(started | cut -d' ' -f1)" banana
    mgem launch; sleep 0.5; type "cherry"; type -k Return; sleep 0.5
    check "one for another desktop is not found" "$(started) $(shown)" " 1"
    type -k Escape; sleep 0.3
    check "Escape closes it" "$(shown)" 0
    mgem launch; sleep 0.5; point 100 600; click; sleep 0.3
    check "and so does a click elsewhere" "$(shown)" 0
    mgem launch; sleep 0.4; mgem launch; sleep 0.3
    check "and the same key" "$(shown)" 0
    check "nothing of it was typed elsewhere" "$(cat /tmp/typed)" ""
    point 30 14; click; sleep 0.3; grim /mgem/.project/tools/check/tmp-desk-menu.png; type -k Home -k Down -k Return; sleep 0.5
    check "the Desk menu opens it" "$(shown)" 1
}

window() {
    programs
    hyprctl eval "hl.exec_cmd('mgem-programs > /tmp/programs.log 2>&1')" > /dev/null; sleep 2.5; grim /mgem/.project/tools/check/tmp-programs.png
    check "the window opens" "$(titles)" Programs
    type "app"; type -k Return; sleep 0.5
    check "Return starts the one that was typed" "$(started)" "apple --new $QML_IMPORT_PATH /tmp $(ulimit -H -c)"
    grim /mgem/.project/tools/check/tmp-programs-found.png
    type -k Escape; sleep 0.3
    local x y; read -r x y < <(hyprctl -j clients | jq -r '.[0] | "\(.at[0]) \(.at[1])"')
    # Apple is the second, below the title and the line with what it is.
    x=$((x + 173)) y=$((y + 95))
    point "$x" "$y"; click; sleep 0.8
    check "one click only selects" "$(started)" ""
    double; sleep 0.5
    check "two start it" "$(started)" "apple --new $QML_IMPORT_PATH /tmp $(ulimit -H -c)"
    settings '{"oneClick": true}'
    click; sleep 0.8
    check "with the setting one does" "$(started)" "apple --new $QML_IMPORT_PATH /tmp $(ulimit -H -c)"
    double; sleep 0.8
    check "and two do it once" "$(started)" "apple --new $QML_IMPORT_PATH /tmp $(ulimit -H -c)"
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.5
    point 63 160; click; sleep 1.5
    check "on the desktop too" "$(titles)" Home/
    grep -iE 'error|warn' /tmp/programs.log | head -5
}

# Waits up to eight seconds until so many points of the screen are pure magenta, and says whether they came.
magenta() { python3 -I -c '
import subprocess, sys, time
until = time.monotonic() + 8
while subprocess.run(["grim", "-t", "ppm", "-"], capture_output=True).stdout.count(b"\xff\0\xff") < int(sys.argv[1]):
    if time.monotonic() > until:
        sys.exit("no picture")
    time.sleep(0.1)
print("drawn")' "$1" 2>&1; }

drawing() { # path side inside
    printf '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="%s" height="%s">%s</svg>' \
        "$2" "$2" "$3" > "$1"
}

hostile() {
    local own=~/.local/share/applications icons=~/.local/share/icons/hicolor work=/tmp/hostile name
    mkdir -p "$work" "$icons/scalable/apps" "$icons/48x48/apps"
    mkfifo "$work/pipe.png" "$icons/48x48/apps/piped.png"
    local ground='<rect width="100%" height="100%" fill="#f0f"/>'
    drawing "$icons/scalable/apps/good.svg" 48 "$ground"
    drawing "$icons/scalable/apps/naming.svg" 48 "<image xlink:href=\"$work/pipe.png\" width=\"48\" height=\"48\"/>"
    cp "$icons/scalable/apps/naming.svg" "$work/naming.svg"
    drawing "$icons/scalable/apps/vast.svg" 999999 "$ground"
    head -c 9000000 /dev/zero | tr '\0' '<' > "$icons/scalable/apps/broken.svg"
    ln -s /dev/zero "$icons/scalable/apps/endless.svg"
    for name in naming piped vast broken endless ../../../../../../tmp/hostile/naming; do
        entry "$own/a${name##*/}${#name}.desktop" "Exec=true" "Icon=$name"
    done
    entry "$own/aword.desktop" "Exec=true" "Icon=constructor"
    entry "$own/apath.desktop" "Exec=true" "Icon=$work/naming.svg"
    entry "$own/apipe.desktop" "Exec=true" "Icon=$work/pipe.png"
    entry "$own/zgood.desktop" "Exec=true" "Icon=good"
    # Qt sees a new folder for icons only when it starts.
    XDG_CURRENT_DESKTOP=MGEM:Hyprland mgem-reload; sleep 3
    mgem launch; sleep 0.5; type "a"; sleep 1
    grim /mgem/.project/tools/check/tmp-launcher-hostile.png
    type -k BackSpace "zgood"
    check "a good picture is drawn after hostile ones were in view" "$(magenta 300)" drawn
    type -k Escape; sleep 0.3
    hyprctl eval "hl.exec_cmd('mgem-programs > /tmp/programs.log 2>&1')" > /dev/null; sleep 3; type "zgood"
    check "and in the window" "$(magenta 1500)" drawn
    check "nothing reached the pipe" "$(timeout 1 sh -c "echo > $work/pipe.png"; echo $?)" 124
    mgem launch; sleep 0.5
    check "the shell still answers" "$(shown)" 1
}

# Puts a stand-in for the sandbox in bin below a folder. It hangs as often as the file "hangs" there says, and writes the
# number of each process that starts it in "readers".
sandbox() {
    mkdir -p "$1/bin"
    cat > "$1/bin/bwrap" <<SH
#!/usr/bin/bash
exec 200> "$1/lock"; flock 200
echo "\$PPID" >> "$1/readers"
left="\$(cat "$1/hangs" 2> /dev/null || echo 0)"
[ "\$left" = 0 ] || { echo "\$((left - 1))" > "$1/hangs"; exec 200>&- sleep 60; }
exec 200>&- /usr/bin/bwrap "\$@"
SH
    chmod +x "$1/bin/bwrap"
}

# The numbers of the processes that read, the first began the others. The keeper of notices is only given the path of
# icons.py, and stays.
readers() {
    grep -lz "[i]cons.py" /proc/[0-9]*/cmdline 2> /dev/null | xargs -r grep -Lz "mgem-keep-notices" 2> /dev/null |
        cut -d/ -f3 | sort -n
}

reading() {
    local work n first
    work="$(mktemp -d)"; sandbox "$work"
    local kept="$work/kept" script=/mgem/qml/Mgem/Pictures/icons.py
    for n in $(seq 0 60); do drawing "$work/$n.svg" "$((n + 20))" '<rect width="100%" height="100%" fill="#f0f"/>'; done
    # A list of the icons from one number to another.
    some() { seq "$1" "$2" | jq -Rnc --arg work "$work" '[inputs | "\($work)/\(.).svg"]'; }
    # Prints the places of those that were read, in their order.
    all() { echo "$1" | PATH="$work/bin:$PATH" timeout 100 python3 -I "$script" "$kept" all 2> /dev/null | tee "$work/told" |
        cut -d' ' -f1 | sort -n | paste -sd' '; }
    file() { echo "$kept/$(cut -d' ' -f2 "$work/told")"; }
    size() { python3 -I -c 'import struct, sys; print(*struct.unpack(">II", open(sys.argv[1], "rb").read(24)[16:]))' "$1"; }
    plain() { # path side: a PNG in one colour
        python3 -I -c '
import struct, sys, zlib
side = int(sys.argv[2])
part = lambda name, data: struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", side, side, 8, 2, 0, 0, 0))
    + part(b"IDAT", zlib.compress((b"\0" + b"\xff\0\xff" * side) * side)) + part(b"IEND", b""))' "$1" "$2"
    }

    all "$(some 0 0)" > /dev/null
    check "a drawing is as large as an icon can be shown" "$(size "$(file)")" "288 288"
    plain "$work/small.png" 48; plain "$work/most.png" 1990; plain "$work/more.png" 2010
    check "a picture with too many points is left out" "$(all "[\"$work/more.png\", \"$work/most.png\"]")" 1
    all "[\"$work/small.png\"]" > /dev/null
    check "a small one is not made larger" "$(size "$(file)")" "48 48"
    first="$(file)"
    for n in 0 40; do
        truncate -s "$n" "$first"
        check "one of which $n bytes are there is made anew" "$(all "[\"$work/small.png\"]") $(size "$first") $(($(stat -c %s "$first") > 60))" "0 48 48 1"
    done

    all "$(some 0 29)" > /dev/null
    # The folder is looked through at the start, and for what is old.
    check "the folder is not looked through for each" "$(some 0 59 | python3 -I -B -c '
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import icons
folder, log, listdir = sys.argv[2], sys.argv[3], os.listdir
def listed(path="."):
    if path == folder:
        with open(log, "a") as file:
            print("listed", file=file)
    return listdir(path)
os.listdir = listed
icons.main(folder, "all")' "$script" "$kept" "$work/listed" > /dev/null; echo $(($(wc -l < "$work/listed") <= 2)))" 1

    rm -r "$kept" "$work/readers"
    all "$(some 0 4)" > /dev/null
    check "icons from outside /usr have a reader each" "$(sort -u "$work/readers" | wc -l)" 5
    rm "$work/readers"
    check "those in /usr have one together" "$(all "$(find /usr/share/icons/hicolor/scalable/ -name '*.svg' -type f | head -5 | jq -Rnc '[inputs]')") $(sort -u "$work/readers" | wc -l)" "0 1 2 3 4 1"

    rm "$work/readers"; n="$(mktemp -d /usr/tmp/XXXXXX)"; cp "$work"/1[0-2].svg "$n"
    check "nor those that a link in /usr leads out to" \
        "$(all "[\"$n/10.svg\", \"$n/11.svg\", \"$n/12.svg\"]") $(sort -u "$work/readers" | wc -l)" "0 1 2 3"
    rm -r "$n"

    local icons=~/.local/share/icons/hicolor
    mkdir -p "$icons/48x48/apps" "$icons/scalable/apps"
    cp "$work/small.png" "$icons/48x48/apps/sealed.png"; plain "$icons/scalable/apps/sealed.png" 50
    all '["sealed"]' > /dev/null
    first="$(size "$(file)")"
    for n in "$icons"/*/apps/sealed.png; do [ "$(size "$n")" != "$first" ] || chmod 0 "$n"; done
    check "an icon has its next file when the first cannot be read" "$(all '["sealed"]') $([ "$(size "$(file)")" != "$first" ] && echo another)" "0 another"

    check "a fault in a process is told of" "$(python3 -I -B -c '
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import icons
print(os.waitstatus_to_exitcode(os.waitpid(icons.begin(lambda: 1 / 0), 0)[1]))' "$script" 2>&1 |
        grep -o "^1$\|^ZeroDivisionError" | paste -sd' ')" "ZeroDivisionError 1"

    rm -r "$kept"; echo 40 > "$work/hangs"
    some 0 40 | PATH="$work/bin:$PATH" timeout 100 python3 -I "$script" "$kept" all > "$work/told" 2> /dev/null &
    n=0; until grep -q "^40 " "$work/told" || [ "$n" = 150 ]; do sleep 0.1; n=$((n + 1)); done
    check "a good one after forty that hang is there within 15 seconds" "$((n < 150))" 1
    echo 0 > "$work/hangs"; wait
    check "and the others when they no longer do" "$(all "$(some 0 40)" | wc -w)" 41

    rm -r "$kept"; echo 1000 > "$work/hangs"
    some 0 40 | PATH="$work/bin:$PATH" python3 -I "$script" "$kept" all > /dev/null 2>&1 &
    sleep 0.7; n="$(readers | wc -l)"; kill -9 "$(readers | head -1)"; wait 2> /dev/null; sleep 0.3
    check "nothing reads on when the one that was asked is gone" "$((n > 1)) $(readers | wc -l)" "1 0"
    n="$(date +%s)"
    check "a run has an end" "$(some 0 40 | PATH="$work/bin:$PATH" timeout 30 python3 -I -B -c '
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import icons
icons.LIMIT = 4
icons.main(sys.argv[2], "all")' "$script" "$kept" > /dev/null 2>&1; echo $(($(date +%s) - n <= 6)))" 1
}

sharp() {
    # Stripes, of 8 points of the screen each.
    local n stripes='<rect width="100%" height="100%" fill="#f0f"/>'
    for n in $(seq 0 4 44); do stripes+="<rect x=\"$n\" width=\"2\" height=\"48\"/>"; done
    drawing /tmp/stripes.svg 48 "$stripes"
    entry ~/.local/share/applications/aaa.desktop "Exec=true" "Icon=/tmp/stripes.svg"
    settings '{"iconSize": 96}'
    hyprctl eval "hl.monitor({ output = '', mode = '1280x720', position = '0x0', scale = 2 })" > /dev/null; sleep 1.5
    hyprctl eval "hl.exec_cmd('mgem-programs')" > /dev/null
    check "the picture is there" "$(magenta 8000)" drawn
    sleep 0.5; grim /mgem/.project/tools/check/tmp-launcher-sharp.png
    check "its edges are sharp" "$(grim -t ppm - | python3 -I -c '
import sys
data = sys.stdin.buffer.read()
_, size, _, points = data.split(b"\n", 3)
width = int(size.split()[0])
rows = [points[at:at + width * 3] for at in range(0, len(points), width * 3)]
row = max(rows, key=lambda row: row.count(b"\xff\0\xff"))
dots = [row[at:at + 3] for at in range(0, len(row), 3)]
from_, to = dots.index(b"\xff\0\xff"), len(dots) - dots[::-1].index(b"\xff\0\xff")
between = sum(dot not in (b"\xff\0\xff", b"\0\0\0") for dot in dots[from_:to])
print("sharp" if between <= 24 else f"{between} of {to - from_} points are blurred")')" sharp
}

pictures() {
    local work kept icons=~/.local/share/icons/hicolor/scalable/apps own=~/.local/share/applications n
    work="$(mktemp -d)"; kept="$work/kept"
    mkdir -p "$work/bin" "$icons"
    for n in $(seq 0 59); do drawing "$icons/many$n.svg" "$((n + 20))" '<rect width="100%" height="100%" fill="#f0f"/>'; done
    sandbox "$work"
    # Prints the places of those that were read, and leaves the names in "told".
    all() { echo "$1" | PATH="$work/bin:$PATH" python3 -I /mgem/qml/Mgem/Pictures/icons.py "$kept" all > "$work/told" 2> "$work/err"
        cut -d' ' -f1 "$work/told" | paste -sd' '; }
    check "each has its place, a path and a name alike, and what is not there is left out" \
        "$(all "[\"many1\", \"none\", \"$icons/many2.svg\", \"../../none\", \"\", \"many3\", \"\\u0000\", \"/usr/\\u0000\", \"/\\ud800\"]" |
            tr ' ' '\n' | sort -n | paste -sd' ')" "0 2 5"
    check "those that are there from before are told first" "$(all '["many9", "many1", "many8", "many3"]' | cut -d' ' -f1,2)" "1 3"
    check "and the others after them" "$(sed 's/ .*//' "$work/told" | tail -n +3 | sort | paste -sd' ')" "0 2"
    local before; before="$(date +%s)"
    echo 2 > "$work/hangs"
    check "one that did not end is tried again after the others" "$(all '["many10", "many11", "many12", "many1"]' > /dev/null; cut -d' ' -f1 "$work/told" | sort -u | paste -sd' ')" "0 1 2 3"
    check "in time" "$(($(date +%s) - before <= 12))" 1
    local one; one="$kept/$(all '["many1"]' > /dev/null; cut -d' ' -f2 "$work/told")"
    rm "$one"; mkfifo "$one"
    check "a pipe in the place of a picture is not shown" "$(all '["many1"]') $(stat -c %F "$one")" "0 regular file"
    python3 -I /mgem/tests/closed_in.py python3 -I /mgem/qml/Mgem/Pictures/icons.py "$work/other" all <<< '["many20", "many21"]' > "$work/seen"
    # The reader of drawings has a folder for fonts in the home folder, and nothing else of that.
    check "they are read in a sandbox" "$(grep -o 'glycin-.*' "$work/seen" | sed 's/ home=[a-z]*//' | sort -u)" \
        "glycin-svg net=own mnt=own user=own pid=own seccomp=yes memory=2000000000"

    # A program that comes while the others are read.
    for n in $(seq 0 59); do entry "$own/many$n.desktop" "Exec=true" "Icon=many$n"; done
    sleep 0.9
    drawing "$icons/late.svg" 48 '<rect width="100%" height="100%" fill="#f0f"/>'
    entry "$own/late.desktop" "Exec=true" "Icon=late"; sleep 3
    mgem launch; sleep 0.5; type "late"
    check "one that is new has its picture" "$(magenta 300)" drawn
    type -k BackSpace -k BackSpace -k BackSpace -k BackSpace "many"
    check "and so have the others" "$(magenta 4000)" drawn
    check "nothing is still reading" "$(readers | wc -l)" 0
}

"$1"
exit "$failed"
