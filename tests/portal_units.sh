#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks with a real systemd that Hyprland's portal in MGEM runs only together with MGEM's part that stands before it,
# with MGEM's settings, and that the portal of another Hyprland on the same computer is left alone by all of that. The
# two portals of Hyprland and its events are stand-ins. Runs only in a container that is thrown away, after
# "helpers/build.sh dist/helpers": "dev network /mgem/tests/portal_units.sh".
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ "$(id -u)" = 0 ] || { echo "This runs only as the root of a container." >&2; exit 2; }
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
id="$(id -u dev)"
as() { runuser -u dev -- env XDG_RUNTIME_DIR="/run/user/$id" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$id/bus" "$@"; }
user() { as systemctl --user "$@"; }
states() { user is-active mgem-share-portal.service mgem-portal.service xdg-desktop-portal-hyprland.service | paste -sd ' '; }
become() { # waits until the three are in these states, and prints the last that it has seen
    for _ in $(seq 50); do [ "$(states)" = "$1" ] && break; sleep 0.1; done
    sleep 0.3; states
}
own=mgem-share-portal.service ours=mgem-portal.service other=xdg-desktop-portal-hyprland.service
units=/usr/lib/systemd/user
parts=/mgem/helpers/cmd/mgem-share-portal/units

install -Dm 0755 /mgem/dist/helpers/mgem-share-portal /usr/libexec/mgem-share-portal || exit 1
install -Dm 0644 -t $units $parts/mgem-share-portal.service
install -Dm 0644 -t $units/mgem-portal.service.d $parts/mgem-share.conf
install -Dm 0644 -t /usr/share/mgem/portal/hypr $parts/xdph.conf
# Programs of their own in the places of the real ones, as the lock tells them apart by their files.
stand_in() { # stand_in UNIT FILE
    install -Dm 0755 /usr/bin/bash "$2"
    printf '[Service]\nExecStart=%s -c "echo $${XDG_CONFIG_HOME:-none} > /tmp/%s; while :; do sleep 100; done"\n' \
        "$2" "$1" > "$units/$1"
}
stand_in $ours /usr/lib64/mgem/hyprland/libexec/xdg-desktop-portal-hyprland
stand_in $other /usr/libexec/xdg-desktop-portal-hyprland

systemctl start systemd-logind "user@$id"
user daemon-reload
user set-environment WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE=made_up
# MGEM's part runs for as long as Hyprland has events to tell.
as python3 -I -c '
import os, socket, sys
os.makedirs(os.path.dirname(sys.argv[1]))
with socket.socket(socket.AF_UNIX) as events:
    events.bind(sys.argv[1])
    events.listen()
    print("ready", flush=True)
    kept = []
    while True:
        kept.append(events.accept())' "/run/user/$id/hypr/made_up/.socket2.sock" > /tmp/events & events=$!
for _ in $(seq 50); do [ -s /tmp/events ] && break; sleep 0.1; done
user start $other
user start $ours
check "Hyprland's portal brings MGEM's part with it" "$(become "active active active")" "active active active"
check "and has MGEM's settings, which the other has not" "$(cat /tmp/$ours /tmp/$other | paste -sd ' ')" "/usr/share/mgem/portal none"
check "where the program that chooses is MGEM's" \
    "$(sed -n 's/^ *custom_picker_binary = //p' "$(cat /tmp/$ours)/hypr/xdph.conf")" /usr/libexec/mgem-share-portal

user kill --signal=KILL $own
check "when MGEM's part is killed it starts again, and Hyprland's ends" "$(become "active inactive active")" "active inactive active"
user start $ours
check "which then starts again too" "$(become "active active active")" "active active active"

user kill --signal=STOP $own
as /usr/libexec/mgem-share-portal end
user kill --signal=CONT $own
check "when MGEM's part hangs, the lock ends Hyprland's portal and not the other" "$(states)" "active failed active"
user reset-failed $ours; user start $ours; become "active active active" > /dev/null

user stop $own
check "both end together, as at a logout" "$(become "inactive inactive active")" "inactive inactive active"
kill "$events"
exit "$failed"
