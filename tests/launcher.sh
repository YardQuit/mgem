#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the programs and how they are started. The parts:
#   launcher.sh entries what is read from .desktop files, in "dev run"
#   launcher.sh box     the box to type in, in a session
#   launcher.sh window  the window, and opening with one click, in a session
# A session is one on a screen of 1280 x 720 at scale 1, started by "dev session", which gives
# it "point", "click", "double" and "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This writes .desktop files, so it runs only in the container." >&2; exit 2; }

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
    # Things that are no names or no icons.
    entry "$system/.desktop" "OnlyShowIn=KDE;"
    entry "$system/x"$'\n'"plain.desktop" "OnlyShowIn=KDE;"
    mkfifo "$work/fifo"; echo > "$work/a picture.png"
    entry "$system/fifo.desktop" "Icon=$work/fifo"
    entry "$system/picture.desktop" "Icon=$work/a picture.png"
    check "what is not for this desktop is left out" \
        "$(XDG_CURRENT_DESKTOP=MGEM:Hyprland XDG_DATA_HOME="$work/own" XDG_DATA_DIRS="$work/a folder:$work/none" \
            bash /mgem/qml/Mgem/Launcher/entries.sh | paste -sd' ')" "hide gone hide gone-path hide kde hide kde-module hide not-here icon $work/a picture.png terminal term terminal term-last"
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

"$1"
exit "$failed"
