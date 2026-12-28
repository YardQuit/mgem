#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the section "Region and time" of the Control Panel in a real MGEM session:
#   region.sh clock     what the clock in the menu bar shows
#   region.sh zones     the time zone and the time, with a timedated that does not exist
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes settings, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-region-$1.png" 2> /dev/null; }
settings() { echo "$1" > ~/.config/mgem/settings.json; sleep 1; }
# The right end of the bar, where the clock is.
bar() { grim -g "900,0 380x27" - | md5sum; }
# Whether the bar changes within two seconds. A minute can end meanwhile, so it is asked twice.
moves() { local before; for _ in 1 2; do before="$(bar)"; sleep 1.7; [ "$(bar)" != "$before" ] || { echo no; return; }; done; echo yes; }
open_panel() {
    mgem-control > /tmp/control.log 2>&1 & sleep 1.8
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-control") | .at | join(" ")')
    point $((x + 70)) $((y + 58 + 4 * 36)); click; sleep 0.5
}

clock() {
    check "the clock stands still between minutes" "$(moves)" no
    local usual; usual="$(bar)"
    open_panel; picture clock
    settings '{ "clockSeconds": true, "clockWeek": true, "clockHours": "12" }'
    picture seconds
    check "with seconds it goes on" "$(moves)" yes
    settings '{ "clockDate": false }'; picture bare
    check "without the date it is another" "$([ "$(bar)" != "$usual" ] && echo yes)" yes
    check "and stands still again" "$(moves)" no
}

zones() {
    . /mgem/tests/made_up_system.sh
    /mgem/tests/made_up_services.py "$state" > "$state/services" 2>&1 &
    told registered > /dev/null; rm -f "$state/told"
    # Prints what the service was told, once there is something.
    asked() { for _ in $(seq 30); do [ -s "$state/told" ] && break; sleep 0.1; done; paste -sd, "$state/told" 2> /dev/null; rm -f "$state/told"; }
    open_panel; picture time
    point $((x + 400)) $((y + 90)); click; sleep 0.4
    type "tokyo jap"; picture zones; type -k Return
    check "a zone is found by city and country" "$(asked)" "SetTimezone Asia/Tokyo True"
    sleep 0.4; picture tokyo
    point $((x + 422)) $((y + 130)); click
    check "the network is left" "$(asked)" "SetNTP False True"
    sleep 0.4; point $((x + 400)) $((y + 170)); click; type -M ctrl a -m ctrl; type "2026-02-31 10:00"; type -k Return; sleep 0.3
    picture misread
    check "a day that does not exist is not set" "$(cat "$state/told" 2> /dev/null)" ""
    type -M ctrl a -m ctrl; type "2027-01-02 03:04"; type -k Return
    check "the clock is set" "$(asked)" "SetTime $(date -d "2027-01-02 03:04" +%s)000000 False True"
    touch "$state/refuse"; sleep 0.4; point $((x + 365)) $((y + 130)); click; sleep 0.6; picture refused
    check "a refusal changes nothing" "$(cat "$state/told" 2> /dev/null)" ""
}

case "${1:-}" in
    clock | zones) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
