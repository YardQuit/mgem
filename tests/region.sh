#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the section "Region and time" of the Control Panel in a real MGEM session:
#   region.sh clock     what the clock in the menu bar shows
#   region.sh region    the region, with a list of regions that is made up
#   region.sh computer  the region of the whole computer, with a localed that does not exist
#   region.sh zones     the time zone and the time, with a timedated that does not exist
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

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
    point $((x + 70)) $((y + 96 + 7 * 36)); click; sleep 0.5
}

clock() {
    check "the clock stands still between minutes" "$(moves)" no
    local usual; usual="$(bar)"
    open_panel; picture clock
    settings '{ "clockSeconds": true, "clockWeek": true, "region": "en_US" }'
    picture seconds
    check "with seconds it goes on" "$(moves)" yes
    settings '{ "clockDate": false }'; picture bare
    check "without the date it is another" "$([ "$(bar)" != "$usual" ] && echo yes)" yes
    check "and stands still again" "$(moves)" no
    local bare; bare="$(bar)"
    settings '{ "clockTime": false, "clockSeconds": true }'; picture date
    check "the date alone is another" "$([ "$(bar)" != "$bare" ] && [ "$(bar)" != "$usual" ] && echo yes)" yes
    check "and stands still, with seconds asked for" "$(moves)" no
}

# Puts a stand-in for "locale -av" in front, with these regions.
made_up_regions() {
    mkdir /tmp/bin
    cat > /tmp/bin/locale <<'SH'
#!/usr/bin/sh
for one in "sv_SE Swedish Sweden" "en_US English United_States" "de_DE German Germany"; do
    set -- $one
    printf 'locale: %s.utf8 archive: x\n---\n language | %s\nterritory | %s\n\n' "$1" "$2" "$3"
done
SH
    chmod +x /tmp/bin/locale
    PATH="/tmp/bin:$PATH"
}

made_up_services() {
    . /mgem/tests/made_up_system.sh
    /mgem/tests/made_up_services.py "$state" > "$state/services" 2>&1 &
    told registered > /dev/null; rm -f "$state/told"
}

region() {
    made_up_regions; open_panel; picture region
    local usual; usual="$(bar)"
    point $((x + 400)) $((y + 90)); click; sleep 0.4; type swed; picture regions; type -k Return; sleep 1
    picture sweden
    check "a region is chosen" "$(jq -r .region ~/.config/mgem/settings.json)" sv_SE
    check "the bar has its names of days" "$([ "$(bar)" != "$usual" ] && echo yes)" yes
    check "it is kept for the next login" "$(cat ~/.local/state/mgem/region)" sv_SE
    point $((x + 850)) $((y + 505)); click; sleep 1
    check "Cancel takes it back" "$(jq -r .region ~/.config/mgem/settings.json),$(cat ~/.local/state/mgem/region)" "null,"
}

computer() {
    made_up_services; made_up_regions
    local file="$state/locale.conf" others="LANG=en_US.UTF-8 LANGUAGE=en:sv LC_MESSAGES=C"
    printf '%s\n' $others > "$file"
    # What is in the computer's file, on one line.
    stands() { paste -sd' ' "$file"; }
    five() { echo "LC_TIME=$1.UTF-8 LC_NUMERIC=$1.UTF-8 LC_MONETARY=$1.UTF-8 LC_MEASUREMENT=$1.UTF-8 LC_PAPER=$1.UTF-8"; }
    # The button, as a picture of it is.
    button() { grim -g "$((x + 346)),$((y + 116)) 332x28" - | md5sum; }
    choose() { point $((x + 500)) $((y + 130)); click; sleep 0.5; type "$1"; sleep 0.2; type -k Return; sleep 1; }

    # The page does not see changes of this file, so what is set comes from asking just before.
    MGEM_LOCALE_FILE=/nowhere/locale.conf open_panel; picture computer
    echo "LC_NAME=sv_SE.UTF-8" >> "$file"; others="$others LC_NAME=sv_SE.UTF-8"
    choose swed; picture computer-sweden
    check "the region is set, and the rest stays" "$(stands)" "$others $(five sv_SE)"
    check "a password may be asked for" "$(tail -n 1 "$state/told" | grep -o 'True$')" True
    check "no setting of the account is made" "$(jq -r .region ~/.config/mgem/settings.json 2> /dev/null)" ""
    rm -f "$state/told"; touch "$state/refuse"
    local before; before="$(stands)"
    choose germ; picture computer-refused
    check "without the password nothing changes" "$(stands),$(cat "$state/told" 2> /dev/null)" "$before,"
    rm "$state/refuse"
    choose "none set"; picture computer-none
    check "none set takes the five away" "$(stands)" "$others"
    hyprctl -j clients | jq -r '.[] | select(.class == "mgem-control") | .pid' | xargs kill; sleep 0.5

    MGEM_LOCALE_FILE="$file" open_panel; sleep 0.5
    local first german; first="$(button)"
    printf '%s\n' $others $(five de_DE) > "$file"; sleep 1.5; picture computer-elsewhere
    german="$(button)"
    check "a change made elsewhere is seen" "$([ "$german" != "$first" ] && echo yes)" yes
    printf '%s\n' $others > "$file"; sleep 1.5
    check "and another" "$([ "$(button)" != "$german" ] && echo yes)" yes
    printf '%s\n' $others $(five de_DE) > "$file"; sleep 1.5
    check "and the one before again" "$(button)" "$german"
}

zones() {
    made_up_services
    # Prints what the service was told, once there is something.
    asked() { for _ in $(seq 30); do [ -s "$state/told" ] && break; sleep 0.1; done; paste -sd, "$state/told" 2> /dev/null; rm -f "$state/told"; }
    open_panel; picture time
    point $((x + 400)) $((y + 331)); click; sleep 0.4
    picture zones; type "tokyo jap"; picture searched; type -k Return
    check "a zone is found by city and country" "$(asked)" "SetTimezone Asia/Tokyo True"
    local there='"service": "org.freedesktop.timedate1", "path": "/org/freedesktop/timedate1"'
    intrude "{\"id\": 99, $there, \"interface\": \"org.freedesktop.timedate1\", \"method\": \"SetTimezone\",\
 \"signature\": \"sb\", \"arguments\": [\"No/Where\", true], \"limit\": 20}"
    sleep 0.6
    check "another program changes nothing with its password" "$(passwords) $(cat "$state/told" 2> /dev/null)" "1 "
    picture tokyo
    point $((x + 422)) $((y + 371)); click
    check "the network is left" "$(asked)" "SetNTP False True"
    check "for a password of its own" "$(passwords)" 1
    sleep 0.4; point $((x + 400)) $((y + 411)); click; type -M ctrl a -m ctrl; type "2026-02-31 10:00"; type -k Return; sleep 0.3
    picture misread
    check "a day that does not exist is not set" "$(cat "$state/told" 2> /dev/null)" ""
    type -M ctrl a -m ctrl; type "2027-01-02 03:04"; type -k Return
    check "the clock is set" "$(asked)" "SetTime $(date -d "2027-01-02 03:04" +%s)000000 False True"
    touch "$state/refuse"; sleep 0.4; point $((x + 365)) $((y + 371)); click; sleep 0.6; picture refused
    check "a refusal changes nothing" "$(cat "$state/told" 2> /dev/null)" ""
}

case "${1:-}" in
    clock | region | computer | zones) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
