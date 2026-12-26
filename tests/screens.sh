#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the setting up of screens in a real MGEM session, with a second screen that
# exists only in memory. Runs inside a session on a screen of 1280 x 720 at scale 1,
# started by "dev session", which gives it "point", "click" and "type". The parts can run
# in sessions side by side:
#   screens.sh trial     trying, keeping and going back
#   screens.sh lost      a screen that is pulled out, and a shell that ends in a trial
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes the screens, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
screens() {
    hyprctl monitors all -j |
        jq -r '[.[] | select(.disabled | not) | "\(.name) \(.scale) \(.transform)"] | sort | join(", ")'
}
ask() { quickshell ipc --path /usr/share/mgem/apps/shell.qml call screens attempt "$1" 2>/dev/null | tail -n 1; }
wanted() { echo "{\"on\": $1, \"mode\": \"preferred\", \"scale\": $2, \"turn\": $3, \"x\": null, \"y\": null}"; }

hyprctl output create headless SECOND > /dev/null; sleep 1

trial() {
    check "two screens" "$(screens)" "SECOND 1 0, WAYLAND-1 1 0"
    check "not every screen can go" "$(ask "{\"SECOND\": $(wanted false 1 0), \"WAYLAND-1\": $(wanted false 1 0)}")" \
        "One screen has to stay on."
    check "a change is tried" "$(ask "{\"SECOND\": $(wanted true 1.5 1)}")" ok
    sleep 2
    check "and shown" "$(screens) $(titles)" "SECOND 1.5 1, WAYLAND-1 1 0 Screens"
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 1.5
    check "closing the question goes back" "$(screens)" "SECOND 1 0, WAYLAND-1 1 0"
    ask "{\"SECOND\": $(wanted true 1.5 0)}" > /dev/null; sleep 1.6; type -k Return; sleep 0.5
    check "it is kept with an answer" "$(screens) $(titles)" "SECOND 1.5 0, WAYLAND-1 1 0 "
    ask "{\"SECOND\": $(wanted false 1 0)}" > /dev/null; sleep 1.6
    check "a screen is switched off" "$(screens)" "WAYLAND-1 1 0"
    sleep 15
    check "without an answer it comes back" "$(screens) $(titles)" "SECOND 1.5 0, WAYLAND-1 1 0 "
}

lost() {
    ask "{\"WAYLAND-1\": $(wanted true 1.6 0)}" > /dev/null; sleep 1
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' < "$process/cmdline" 2>/dev/null | grep -q 'apps/shell.qml'; then kill -KILL "${process#/proc/}"; fi
    done
    check "the shell ends in a trial" "$(screens)" "SECOND 1 0, WAYLAND-1 1.6 0"
    hyprctl eval 'hl.exec_cmd("mgem-shell")' > /dev/null; sleep 3
    check "the next one goes back" "$(screens)" "SECOND 1 0, WAYLAND-1 1 0"

    mgem-control > /dev/null 2>&1 & sleep 1.8
    read -r x y < <(hyprctl -j clients | jq -r '.[0].at | "\(.[0]) \(.[1])"')
    press() { point $((x + $1)) $((y + $2)); click; sleep "$3"; }
    press 70 204 0.5; grim -o WAYLAND-1 /tmp/displays.png
    press 441 111 0.3; press 369 363 0.3; press 325 403 2
    check "the page has a change tried" "$(screens) $(titles)" "SECOND 1 1, WAYLAND-1 1 0 Control Panel Screens"
    hyprctl dispatch 'hl.dsp.window.close({ window = "title:^Screens$" })' > /dev/null; sleep 1.5
    check "and it goes back" "$(screens) $(titles)" "SECOND 1 0, WAYLAND-1 1 0 Control Panel"
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.4

    ask "{\"WAYLAND-1\": $(wanted false 1 0)}" > /dev/null; sleep 1.6; type -k Return; sleep 0.5
    check "the first is off" "$(screens)" "SECOND 1 0"
    hyprctl output remove SECOND > /dev/null; sleep 1.5
    check "with the other pulled out it comes on again" "$(screens)" "WAYLAND-1 1 0"
    check "no mistakes in the config" "$(hyprctl configerrors | tr -d '\n')" ""
}

case "${1:-}" in
    trial | lost) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
