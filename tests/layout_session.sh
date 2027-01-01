# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Sourced by the tests of layouts that start programs, after container.sh: made-up programs, a layout with them, and how
# their windows stand.
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
export XDG_CURRENT_DESKTOP=MGEM:Hyprland LC_ALL=C.UTF-8
settings=~/.config/mgem/settings.json
lua() { hyprctl eval "$1" > /dev/null; sleep "${2:-0.3}"; }
act() { lua "hl.dispatch(hl.dsp.$1)" "${2:-0.3}"; }
go() { act "focus({ workspace = $1 })"; }

# A program with this id, whose steps are as made_up_program.py takes them.
program() { # id, steps
    local id=$1 step line="/mgem/tests/made_up_program.py"
    shift
    if [ "$1" = --single ]; then line+=" --single"; shift; fi
    line+=" $id"
    for step; do line+=" \"$step\""; done
    mkdir -p ~/.local/share/applications
    printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=The $id" "Exec=${wrap:-}python3 $line" \
        > ~/.local/share/applications/"$id".desktop
}
# Saves the layout "Work" of three places, with these programs, and goes to workspace 2.
layout() {
    echo '{"stripLayouts": [{"name": "Work", "widths": [40, 25, 35], "programs": ["'"$1"'", "'"$2"'", "'"$3"'"]},
        {"name": "Plain", "widths": [50, 50]}]}' > "$settings"
    sleep 1.5
    go 2
}
# Changes the settings as jq says.
change() { jq -c "$1" "$settings" > /tmp/new && cp /tmp/new "$settings"; sleep "${2:-1.5}"; }
# Opens a window, or a dialog, as the person does, of a program with this name.
opens() { hyprctl eval "hl.exec_cmd('python3 /mgem/tests/made_up_program.py $2 \"$1\"')" > /dev/null; }
own() { opens "window $1" "${2:-own}"; }
dialog() { opens "dialog $1" "${2:-own}"; }
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
await() { # title
    for _ in $(seq 80); do
        hyprctl -j clients | jq -e --arg title "$1" 'any(.[]; .title == $title and .mapped)' > /dev/null && break
        sleep 0.1
    done
    sleep "${2:-0.7}"
}
# The windows of a workspace from left to right, each with its width.
row() {
    hyprctl -j clients | jq -r --arg name "$1" '[.[] | select(.workspace.name == $name and (.floating | not))]
        | sort_by(.at) | map("\(.title) \(.size[0])") | join(", ")'
}
small() { hyprctl -j clients | jq -r '[.[] | select(.floating) | "\(.title) on \(.workspace.name)"] | sort | join(", ")'; }
used() { hyprctl -j activewindow | jq -r '.title // ""'; }
place() { hyprctl -j activeworkspace | jq -r .name; }
# Makes the time to wait for programs run out.
expire() {
    sed -i 's/\["till"\] = [0-9.]*/["till"] = 1/g' "$XDG_RUNTIME_DIR/mgem-places.lua"
    hyprctl reload config-only > /dev/null; sleep 0.8
}
# Notes each window that has the keyboard from now on, for `had`.
watch() {
    : > /tmp/had
    python3 -c '
import os, socket
events = socket.socket(socket.AF_UNIX)
events.connect(os.environ["XDG_RUNTIME_DIR"] + "/hypr/" + os.environ["HYPRLAND_INSTANCE_SIGNATURE"] + "/.socket2.sock")
for line in events.makefile(errors="replace"):
    if line.startswith("activewindow>>") and line.count(",") and line.strip() != "activewindow>>,":
        with open("/tmp/had", "a") as had:
            print(line.strip().split(",", 1)[1], file=had)
' &
    sleep 0.4
}
had() { uniq /tmp/had | paste -sd' '; }
