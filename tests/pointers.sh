#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the settings for one pointing device in the Control Panel in a real MGEM session. The devices
# are made up by a stand-in for hyprctl and a file in the place of the kernel's, for the container has none:
#   pointers.sh own    a device gets its own, and Cancel takes them back
#   pointers.sh away   what is shown while devices come and go
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives it
# "point", "click" and "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes settings, so it runs only in the container." >&2; exit 2; }
state="$(mktemp -d)"
export STATE="$state" MGEM_INPUT_FILE="$state/input"
mkdir "$state/bin"
cat > "$state/bin/hyprctl" <<'SH'
#!/usr/bin/sh
case "$1" in
    devices) cat "$STATE/devices" ;;
    *) PATH="${PATH#*:}" exec hyprctl "$@" ;;
esac
SH
chmod +x "$state/bin/hyprctl"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-pointers-$1.png" 2> /dev/null; }
# Plugs in the devices with these names, and takes out the others.
plugged() {
    local name number=0
    : > "$state/input.new"
    for name in "$@"; do
        printf 'I: Bus=0003\nN: Name="%s"\nS: Sysfs=/devices/usb1/input/input%s\nH: Handlers=mouse%s event%s \nB: PROP=0\nB: EV=17\n\n' \
            "$name" "$number" "$number" "$number" >> "$state/input.new"
        number=$((number + 1))
    done
    mv "$state/input.new" "$state/input"
    jq -nc '{mice: [$ARGS.positional[] | {name: (ascii_downcase | gsub("[ ,]"; "-"))}]}' --args "$@" > "$state/devices.new"
    mv "$state/devices.new" "$state/devices"
}
kept() { jq -c '[.pointers[]? | [.name, .pointerSpeed]]' ~/.config/mgem/settings.json 2> /dev/null; }
# Goes to a setting by searching for it.
seek() { type -M ctrl f -m ctrl; type "$1"; type -k Return; sleep 0.3; }

# What Hyprland was told of the devices.
told() { grep 'pointers = ' ~/.local/state/mgem/hyprland-look.lua; }
open_panel() { PATH="$state/bin:$PATH" mgem-control > "$state/log" 2>&1 & sleep 2.5; }

# With a line separator and a tab, and a space last.
odd=$'Odd, "Mouse" \\ \xe2\x80\xa8\t}) os.exit() '
name="$(echo "$odd" | tr 'A-Z ,' 'a-z--')"

own() {
    echo '{"gap": 4}' > ~/.config/mgem/settings.json
    plugged "Big Mouse" "$odd"
    open_panel
    seek "pointing device"; picture page
    type -k space; sleep 0.4; picture list
    type "odd"; type -k Return; sleep 0.4
    seek "settings for one device"
    type -k Tab -k space; sleep 0.8; picture own
    check "the device that was chosen has its own" "$(kept)" "$(jq -nc '[[$ARGS.positional[0], 0]]' --args "$name")"
    seek "speed of the device"
    type -k Right -k Right; sleep 0.8
    check "its speed is changed" "$(kept | jq '.[0][1]')" 2
    check "Hyprland is told of it" "$(told | grep -cF 'speed = 2, acceleration = true')" 1
    check "and its name adds nothing to the config" "$(hyprctl configerrors | tr -d '\n')" ""
    type -k Escape; sleep 1
    check "Cancel takes it back" "$(jq -c . ~/.config/mgem/settings.json)" '{"gap":4}'
    check "also for Hyprland" "$(told | tr -s ' ')" " pointers = { },"
}

away() {
    jq -nc '{pointers: [{name: $ARGS.positional[0], pointerSpeed: 2, note: "mine"}]}' --args "$name" > ~/.config/mgem/settings.json
    plugged "Big Mouse" "$odd"
    open_panel
    seek "speed of the device"; picture there
    plugged "A Mouse" "Big Mouse" "$odd"; sleep 2.6
    echo not-json > "$state/devices"; sleep 2.6; picture unanswered
    type -k Right; sleep 0.8
    check "one that is plugged in does not take its place, nor does silence" "$(kept | jq -c '[length, .[0][1]]')" "[1,3]"
    check "what was written there by hand stays" "$(jq -r '.pointers[0].note' ~/.config/mgem/settings.json)" mine
    plugged "Big Mouse"; sleep 2.6; picture away
    check "they are kept while it is away" "$(kept | jq length)" 1
    seek "settings for one device"
    type -k space; sleep 0.8; picture gone
    check "and go when they are not wanted" "$(kept)" "[]"
    check "also for Hyprland" "$(told | tr -s ' ')" " pointers = { },"
}

case "${1:-}" in
    own | away) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
grep -iE 'error|warn' "$state/log" | grep -vE 'locale|upower|pipewire|workspace'
exit "$failed"
