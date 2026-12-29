#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the sound in a real MGEM session: "sound.sh page" the Control Panel's page for it,
# "sound.sh bar" the volume in the menu bar, "sound.sh keys" the keys for it and for brightness. PipeWire runs in the container, with devices
# that exist only there. Runs inside a session on a screen of 1280 x 720 at scale 1,
# started by "dev session", which gives it "point", "click" and "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This makes sound devices, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
output() { # name, title
    pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=$1 node.description=\"$2\"
        media.class=Audio/Sink object.linger=true audio.position=[FL FR] monitor.channel-volumes=true }" > /dev/null 2>&1
}
id() { pw-dump 2> /dev/null | jq -r --arg name "$1" '.[] | select(.info.props["node.name"] == $name) | .id'; }
default() { wpctl inspect "@DEFAULT_AUDIO_$1@" 2> /dev/null | sed -n 's/.*node.name = "\(.*\)"/\1/p'; }
volume() { wpctl get-volume "$(id "$1")" 2> /dev/null; }

pipewire > /tmp/pipewire.log 2>&1 &
sleep 0.5
wireplumber > /tmp/wireplumber.log 2>&1 &
sleep 1.5
output speakers "Desk speakers"
output phones "Head <b>phones</b>"
# A program that hands out noise as a microphone would.
pw-cat --playback --raw --rate 48000 --channels 2 --format s16 \
    -P '{ media.class = Audio/Source node.name = microphone node.description = "Desk microphone" }' \
    /dev/urandom > /tmp/microphone.log 2>&1 &
sleep 0.5
wpctl set-default "$(id speakers)" 2> /dev/null
wpctl set-volume "$(id speakers)" 0.4 2> /dev/null
pw-cat --playback --raw --rate 48000 --channels 2 --format s16 \
    -P '{ application.name = "Some Player" node.name = player }' \
    /dev/zero > /tmp/player.log 2>&1 &
sleep 0.5

for process in /proc/[0-9]*; do
    if tr '\0' ' ' < "$process/cmdline" 2>/dev/null | grep -q 'apps/shell.qml'; then kill "${process#/proc/}"; fi
done
sleep 0.5
hyprctl eval "hl.exec_cmd('mgem-shell')" > /dev/null
sleep 2

if [ "$1" = keys ]; then
    # The made-up keyboard numbers its keys as it likes, so they are told by name.
    hyprctl eval 'hl.config({ input = { resolve_binds_by_sym = true } })' > /dev/null
    type -k XF86AudioRaiseVolume
    check "a key makes it louder" "$(volume speakers)" "Volume: 0.45"
    type -k XF86AudioLowerVolume -k XF86AudioLowerVolume
    check "another softer" "$(volume speakers)" "Volume: 0.35"
    type -k XF86AudioMute
    check "one mutes" "$(volume speakers)" "Volume: 0.35 [MUTED]"
    type -k XF86AudioRaiseVolume
    check "louder ends that" "$(volume speakers)" "Volume: 0.40"
    wpctl set-volume "$(id speakers)" 0.98 2> /dev/null
    type -k XF86AudioRaiseVolume -k XF86AudioRaiseVolume
    check "100 is the end" "$(volume speakers)" "Volume: 1.00"
    type -k XF86AudioMicMute
    check "the microphone has a key" "$(volume microphone)" "Volume: 1.00 [MUTED]"

    # The container has no screen with a brightness, so a stand-in notes what is asked.
    mkdir -p /tmp/bin
    printf '#!/bin/sh\necho "$@" >> /tmp/brightness\n' > /tmp/bin/brightnessctl
    chmod +x /tmp/bin/brightnessctl
    hyprctl eval "hl.env('PATH', '/tmp/bin:$PATH')" > /dev/null
    type -k XF86MonBrightnessUp -k XF86MonBrightnessDown
    check "brightness has keys" "$(sed 's/.* //' /tmp/brightness | xargs)" "5%+ 5%-"
    exit "$failed"
fi

if [ "$1" = bar ]; then
    louder="$(grim -g "1035,0 75x27" - | md5sum)"
    point 1072 14; click right; sleep 0.3
    check "the right button mutes" "$(volume speakers)" "Volume: 0.40 [MUTED]"
    grim /mgem/.project/tools/check/tmp-muted.png 2> /dev/null
    check "the bar shows it" "$([ "$(grim -g "1035,0 75x27" - | md5sum)" != "$louder" ] && echo yes)" yes
    # The text is shorter now, so the clock's neighbour begins further right.
    point 1086 14; click right; sleep 0.3
    check "and gives the sound back" "$(volume speakers)" "Volume: 0.40"
    outer_hold wheel -1
    check "the wheel makes it louder by 2 percent" "$(volume speakers)" "Volume: 0.42"
    echo '{ "volumeStep": 1 }' > ~/.config/mgem/settings.json; sleep 0.8
    outer_hold wheel 1
    check "or by what is set" "$(volume speakers)" "Volume: 0.41"
    grim /mgem/.project/tools/check/tmp-loud.png 2> /dev/null
    point 1072 14; click; sleep 0.6; grim /mgem/.project/tools/check/tmp-volume.png 2> /dev/null
    type -k Right; type -k Right
    check "a click opens a slider, which has the keys" "$(volume speakers)" "Volume: 0.43"
    point 1060 48; click; sleep 0.3
    check "and the mouse" "$([ "$(volume speakers)" != "Volume: 0.43" ] && echo yes)" yes
    wpctl set-volume "$(id speakers)" 0.4 2> /dev/null; sleep 0.3
    point 600 500; click; sleep 0.4; type -k Right
    check "a click elsewhere closes it" "$(volume speakers)" "Volume: 0.40"
    point 1072 14; click; sleep 0.4; type -k Escape; type -k Right
    check "and so does Escape" "$(volume speakers)" "Volume: 0.40"
    wpctl set-volume "$(id speakers)" 0.99 2> /dev/null; sleep 0.3
    point 1072 14; outer pointer scroll -30; sleep 0.3
    check "the wheel stops at 100" "$(volume speakers)" "Volume: 1.00"
    outer pointer scroll 30; sleep 0.3
    check "and makes it softer" "$([ "$(volume speakers)" != "Volume: 1.00" ] && echo yes)" yes
    echo '{ "barFontSize": 20 }' > ~/.config/mgem/settings.json; sleep 1
    point 1010 17; click; sleep 0.6
    # From the slider's left line to its right one.
    wide="$(grim -g "500,45 780x1" -t ppm - | python3 -I -c '
import sys
row = sys.stdin.buffer.read()[-780 * 3:]
dark = [i for i in range(780) if max(row[3 * i:3 * i + 3]) < 80]
print(dark[-1] - dark[0] if dark else 0)')"
    grim /mgem/.project/tools/check/tmp-volume-large.png 2> /dev/null
    check "the slider follows the bar's font" "$([ "$wide" -gt 420 ] && echo "yes" || echo "$wide wide")" yes
    exit "$failed"
fi

listeners() { pw-dump 2> /dev/null | jq '[.[] | select(.info.props["media.class"] == "Stream/Input/Audio")] | length'; }
# The Control Panel as high as the screen, so that its settings are at the places below.
place_panel() {
    hyprctl dispatch 'hl.dsp.window.resize({ x = 700, y = 680, relative = false })' > /dev/null; sleep 0.3
    hyprctl dispatch 'hl.dsp.window.move({ x = 290, y = 34, relative = false })' > /dev/null; sleep 0.5
}
# How many dots of the level are black.
level() { grim -t ppm -g "639,628 324x1" - | tail -c 972 | od -An -v -tx1 -w3 | grep -c "00 00 00"; }

mgem-control > /tmp/control.log 2>&1 &
sleep 2
read -r x y < <(hyprctl -j clients | jq -r '.[0].at | "\(.[0]) \(.[1])"')
point $((x + 90)) $((y + 168)); click; sleep 1
check "nor while its level is out of view" "$(listeners)" 0
point $((x + 90)) $((y + 96)); click; sleep 0.3
place_panel
check "the microphone is not opened for the other pages" "$(listeners)" 0
point 380 202; click; sleep 0.7
check "the page for the sound opens it" "$(listeners)" 1
check "its level is shown" "$([ "$(level)" -gt 50 ] && echo yes)" yes
point 937 588; click; sleep 0.5
check "the input is muted" "$(volume microphone)" "Volume: 1.00 [MUTED]"
check "and its level is nothing" "$(level)" 0

point 741 455; click; sleep 0.3
check "the slider sets the output" "$(volume speakers)" "Volume: 0.50"
point 937 455; click; sleep 0.3
check "Mute mutes it" "$(volume speakers)" "Volume: 0.50 [MUTED]"
outer pointer scroll 900; sleep 0.8; grim /mgem/.project/tools/check/tmp-sound-end.png 2> /dev/null
point 741 274; click; sleep 0.3
check "a program has its own volume" "$(volume player)" "Volume: 0.50"
outer pointer scroll -900; sleep 0.8
wpctl set-volume "$(id speakers)" 0.2 2> /dev/null
wpctl set-mute "$(id speakers)" 0 2> /dev/null
sleep 0.4
check "a change from elsewhere moves the slider" \
    "$(grim -t ppm -g "680,455 1x1" - | tail -c 3 | od -An -tx1)" " ff ff ff"

point 800 415; click; sleep 0.5
check "the list keeps the microphone closed" "$(listeners)" 0
point 420 108; click; sleep 0.5
check "another output is used" "$(default SINK)" phones
grim /tmp/sound-page.png
type -k Escape; sleep 0.5
check "Cancel leaves the sound as it is" "$(default SINK), $(volume speakers)" "phones, Volume: 0.20"
check "and closes the microphone" "$(listeners)" 0
exit "$failed"
