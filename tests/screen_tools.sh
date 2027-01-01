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
    # Not by "type", which is the function here that types.
    *) command -v "$tool" > /dev/null ;;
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
# How many programs there are that let the screen stand still, and waiting until one can choose on it.
capture() { processes apps/capture.qml | wc -l; }
choosing() { wait_for 1 layer mgem-capture; sleep 0.4; }
# The colour of a place in a picture.
colour() {
    python3 -I - "$@" <<'P'
import cairo, sys
picture = cairo.ImageSurface.create_from_png(sys.argv[1])
at = int(sys.argv[3]) * picture.get_stride() + int(sys.argv[2]) * 4
blue, green, red = picture.get_data()[at:at + 3]
print(f"{red:02x}{green:02x}{blue:02x}")
P
}
# Moves the pointer on to a place in steps of some units, as a hand does; "point" has it there at once. Not by
# Hyprland, which tells a window nothing of each step then. A busy window is told of several steps as one, so where each
# of them matters there is a PAUSE in seconds after it.
walk() { # walk X Y STEP [PAUSE]
    local x y
    IFS=', ' read -r x y < <(hyprctl cursorpos)
    while read -r x y; do WAYLAND_DISPLAY=wayland-0 wlrctl pointer move "$x" "$y"; sleep "${4:-0}"; done \
        < <(python3 -I -c 'import math, sys
x, y, step = map(int, sys.argv[1:])
steps = math.ceil(math.hypot(x, y) / step)
for at in range(steps):
    print(*(round(way * (at + 1) / steps) - round(way * at / steps) for way in (x, y)))' \
            $(($1 - x)) $(($2 - y)) "$3")
}
# Walks the last bit of the way to a place. What a program has asked for takes no click before that.
lead() { point $(($1 - 50)) $(($2 - 50)); walk "$1" "$2" 7; }
one() { window one "#204060" 200 150 500 300 -o hide_window_decorations=yes; }
place() { hyprctl -j clients | jq -r --arg title "$1" '.[] | select(.title == $title) | (.at + .size) | join(",")'; }
# A question for a password is only a layer to all but mgem-shell, as is what it shows while the screens go off.
question() { # question [NAME]
    export LAYER="${1:-mgem-password}"
    cat > /tmp/question.qml <<'Q'
import QtQuick
import Quickshell
import Quickshell.Wayland
ShellRoot {
    PanelWindow {
        implicitWidth: 300; implicitHeight: 200; color: "#ff00ff"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: Quickshell.env("LAYER")
    }
}
Q
    quickshell --path /tmp/question.qml > /dev/null 2>&1 & question=$!
    wait_for 1 layer "$LAYER"; sleep 0.3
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
