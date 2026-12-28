#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the section "Region and time" of the Control Panel in a real MGEM session:
#   region.sh clock     what the clock in the menu bar shows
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

case "${1:-}" in
    clock) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
