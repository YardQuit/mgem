# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Sourced by the tests of what takes something from the screen, inside a session on a screen of
# 1280 x 720 at scale 1. "dev session" starts one and gives it "point", "click", "drag" and "type".

. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

# Without one of these a check could pass and say nothing.
for tool in cairo cmp drag file flock grim gio hyprctl jq kitty mgem-lock mgem-picker mgem-screenshot point click \
    python3 quickshell type wl-copy wl-paste; do
    case "$tool" in
    cairo) python3 -I -c 'import cairo' ;;
    *) type -P "$tool" > /dev/null ;;
    esac || { echo "FAIL $tool is not here"; exit 1; }
done

failed=0
check() { # check WHAT IS WANTED
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
wait_for() { # wait_for WANTED COMMAND...
    local wanted="$1"; shift
    for _ in $(seq 50); do [ "$("$@")" = "$wanted" ] && return; sleep 0.1; done
}
# Whether a layer with this name is there, by Hyprland.
layer() { hyprctl -j layers | grep -c "\"namespace\": \"$1\""; }
# How many windows a program of MGEM has.
windows() { hyprctl -j clients | grep -c "\"class\": \"$1\""; }
# Prints the numbers of the processes of Quickshell with this file.
processes() {
    local process
    for process in /proc/[0-9]*; do
        { tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null | grep -q "^quickshell .*$1" && echo "${process#/proc/}"
    done
}
window() { # window TITLE COLOUR X Y WIDTH HEIGHT [OPTION...]: of one colour, there
    kitty --title "$1" -o background="$2" -o cursor="$2" "${@:7}" sleep 1000 2> /dev/null &
    for _ in $(seq 100); do hyprctl -j activewindow | grep -q "\"title\": \"$1\"" && break; sleep 0.1; done
    sleep 0.3
    hyprctl eval "local w = 'title:^$1\$'; hl.dispatch(hl.dsp.window.resize({ window = w, x = $5, y = $6 }))
        hl.dispatch(hl.dsp.window.move({ window = w, x = $3, y = $4 }))" > /dev/null
    sleep 0.5
}
# What Quickshell has to say about the program that is in a file.
complaints() { grep -E 'WARN|ERROR' "$1" | grep -v locale; }

# The keyboard of "type" has its keys in other places than a real one.
echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
hyprctl reload > /dev/null; sleep 0.5
# The notices are on the bus of the session, which the tests are not started from.
export "$(tr '\0' '\n' < "/proc/$(processes apps/shell.qml)/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=')"
# What the last notice said, and how many there are. It takes a moment until they are in the file.
kept_notices=~/.local/state/mgem/notices.json
told() { tail -1 "$kept_notices" 2> /dev/null | jq -r '.notices[0] | "\(.title // "") \(.text // "")"'; }
notices() { cat "$kept_notices" 2> /dev/null | tail -1 | jq -s '.[0].notices | length'; }
settings=~/.config/mgem/settings.json
