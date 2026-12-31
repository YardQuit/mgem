#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the setting up of screens in a real MGEM session, with a second screen that
# exists only in memory. Runs inside a session on a screen of 1280 x 720 at scale 1,
# started by "dev session", which gives it "point", "click" and "type". The parts can run
# in sessions side by side:
#   screens.sh trial     trying, keeping and going back
#   screens.sh main      which screen has the icons
#   screens.sh locked    that the lock screen can be used on both
#   screens.sh stay      that workspaces stay on their screen when others come and go
#   screens.sh lost      a screen that is pulled out, and a shell that ends in a trial
#   screens.sh refresh   the lower rate on battery and the variable refresh rate. What the screens can do and what
#                        is said of the plug are made up: the screens of a test have one rate and cannot vary it.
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

# Tells the screen of each workspace that is always there, and what each screen shows.
places() {
    hyprctl -j workspaces | jq -r '[.[] | select(.name | IN("1", "2", "3")) | "\(.name) \(.monitor)"] | sort | join(", ")'
}
shown() { hyprctl -j monitors | jq -r '.[] | select(.name == "WAYLAND-1").activeWorkspace.name'; }
use() { hyprctl eval "hl.dispatch(hl.dsp.$1)" > /dev/null; sleep 0.5; }

stay() {
    local home="1 WAYLAND-1, 2 WAYLAND-1, 3 WAYLAND-1"
    # A remote desktop makes a screen, uses it and gives it a size.
    use 'focus({ monitor = "SECOND" })'
    hyprctl eval 'hl.monitor({ output = "SECOND", mode = "1000x700@60", position = "auto", scale = 1 })' > /dev/null; sleep 1
    hyprctl output create headless THIRD > /dev/null; sleep 1
    check "new screens take no workspace" "$(places), shown $(shown)" "$home, shown 1"
    hyprctl output remove THIRD > /dev/null; sleep 1
    use 'workspace.move({ workspace = 2, monitor = "SECOND" })'
    use 'focus({ monitor = "WAYLAND-1" })'
    hyprctl output create headless THIRD > /dev/null; sleep 1
    check "one that is moved stays where it was put" "$(places)" "1 WAYLAND-1, 2 SECOND, 3 WAYLAND-1"
    hyprctl reload > /dev/null; sleep 1.5
    check "also when the settings are read again" "$(places)" "1 WAYLAND-1, 2 SECOND, 3 WAYLAND-1"
    hyprctl output remove THIRD > /dev/null; hyprctl output remove SECOND > /dev/null; sleep 1.2
    check "without its screen it comes back" "$(places), shown $(shown)" "$home, shown 1"
}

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

# Tells on which screens there are icons at the top left.
icons() {
    hyprctl -j monitors | jq -r '.[] | "\(.name) \(.x) \(.y)"' | sort | while read -r name x y; do
        [ "$(colours "$((x + 20)),$((y + 40)) 90x70")" -gt 1 ] && echo "$name"
    done | paste -sd,
}
# Tells how many colours there are in a part of the screens, "X,Y WIDTHxHEIGHT".
colours() { grim -s 1 -g "$1" -t ppm - | tail -c "$((3 * $(tr x "*" <<< "${1##* }")))" | od -An -v -tx1 -w3 | sort -u | wc -l; }

main() {
    check "the first screen has the icons" "$(icons)" WAYLAND-1
    local second="{\"SECOND\": $(wanted true 1 0 | sed 's/}$/, "main": true}/')}"
    ask "$second" > /dev/null; sleep 1.6; type -k Return; sleep 1
    check "the one that was chosen has them" "$(icons)" SECOND
    grim /mgem/.project/tools/check/tmp-main.png 2> /dev/null
    ask "{\"WAYLAND-1\": $(wanted true 1.25 0)}" > /dev/null; sleep 1.6; type -k Return; sleep 1
    check "another change leaves them there" "$(icons)" SECOND
    hyprctl output remove SECOND > /dev/null; sleep 1.5
    check "without it they come back" "$(icons)" WAYLAND-1
    hyprctl output create headless SECOND > /dev/null; sleep 2
    check "and with it they return" "$(icons)" SECOND

    # The map in an open Control Panel says which one it is.
    mgem-control > /dev/null 2>&1 & sleep 1.8
    local x y before during
    read -r x y < <(hyprctl -j clients | jq -r '.[0].at | "\(.[0]) \(.[1])"')
    map() { grim -s 1 -g "$((x + 210)),$((y + 70)) 460x125" -t ppm - | md5sum; }
    point $((x + 70)) $((y + 132)); click; sleep 0.6
    try_main() { ask "{\"WAYLAND-1\": $(wanted true 1.25 0 | sed 's/}$/, "main": true}/')}" > /dev/null; sleep 1.6; }
    leave_it() { hyprctl dispatch 'hl.dsp.window.close({ window = "title:^Screens$" })' > /dev/null; sleep 1.5; }
    # Names that are drawn anew have other edges than those from the start, so a first round goes before.
    try_main; leave_it; before=$(map)
    try_main; during=$(map)
    check "the map follows a change of nothing else" "$([ "$before" != "$during" ] && echo yes)" yes
    leave_it
    check "and goes back with it" "$([ "$before" = "$(map)" ] && echo yes)" yes
}

locked() {
    mgem-lock wait; sleep 1; type abc
    grim /mgem/.project/tools/check/tmp-locked.png 2> /dev/null
    local name x y wide high
    while read -r name x y wide high; do
        check "$name can be unlocked" \
            "$([ "$(colours "$((x + wide / 2 - 100)),$((y + high / 2 - 60)) 200x120")" -gt 1 ] && echo yes)" yes
    done < <(hyprctl -j monitors | jq -r '.[] | "\(.name) \(.x) \(.y) \(.width / .scale | floor) \(.height / .scale | floor)"')
}

lost() {
    ask "{\"WAYLAND-1\": $(wanted true 1.6 0)}" > /dev/null; sleep 1
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' < "$process/cmdline" 2>/dev/null | grep -q 'apps/shell.qml'; then kill -KILL "${process#/proc/}"; fi
    done
    check "the shell ends in a trial" "$(screens)" "SECOND 1 0, WAYLAND-1 1.6 0"
    sleep 4
    check "the next one goes back" "$(screens)" "SECOND 1 0, WAYLAND-1 1 0"

    mgem-control > /dev/null 2>&1 & sleep 1.8
    read -r x y < <(hyprctl -j clients | jq -r '.[0].at | "\(.[0]) \(.[1])"')
    press() { point $((x + $1)) $((y + $2)); click; sleep "$3"; }
    press 70 132 0.5; grim -o WAYLAND-1 /tmp/displays.png
    press 582 111 0.3; press 426 402 0.3; press 382 440 2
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

# Stops mgem-shell and what starts it anew.
end_shell() {
    local process
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' 2>/dev/null < "$process/cmdline" | grep -qE 'bin/mgem-shell|apps/shell.qml'; then
            kill -KILL "${process#/proc/}" 2>/dev/null
        fi
    done
    sleep 0.5
}
# A made-up UPower, and a hyprctl that says what the screen eDP-1 can do.
refresh_setup() {
    export XDG_CURRENT_DESKTOP=MGEM:Hyprland
    . /mgem/tests/made_up_upower.sh
    made=$(mktemp -d)
    cat > "$made/hyprctl" <<'STAND'
#!/usr/bin/bash
real=$(PATH=${PATH#*:} command -v hyprctl)
[ "$*" = "monitors all -j" ] || exec "$real" "$@"
"$real" "$@" | jq 'map(if .name == "eDP-1" then .hardwareDetails.vrrCapable = true
    | .availableModes = ["\(.width)x\(.height)@165.00Hz", "\(.width)x\(.height)@60.00Hz"] else . end)'
STAND
    chmod +x "$made/hyprctl"
    upower_start
}
start_shell() {
    hyprctl eval "hl.exec_cmd(\"env DBUS_SYSTEM_BUS_ADDRESS=$upower_bus PATH=$made:$PATH mgem-shell\")" > /dev/null
    sleep 5
}
own() { hyprctl monitors all -j | jq -r '.[] | select(.name == "eDP-1") | "\(.refreshRate | round) \(.scale) \(.x) \(.y)"'; }
rate() { own | cut -d' ' -f1; }
rules=~/.local/state/mgem/hyprland-screens.lua
written() { stat -c %y "$rules"; }
keep() { sleep 1.6; type -k Return; sleep 1; }

refresh() {
    hyprctl output remove SECOND > /dev/null; hyprctl output create headless eDP-1 > /dev/null
    end_shell; refresh_setup; plugged true; start_shell
    local size mode before
    size=$(hyprctl monitors -j | jq -r '.[] | select(.name == "eDP-1") | "\(.width)x\(.height)"')
    mode="\"on\": true, \"mode\": \"$size@165.00\", \"scale\": 1, \"turn\": 0, \"x\": 1280, \"y\": 0"
    check "a rate and a variable one are tried" \
        "$(ask "{\"eDP-1\": {$mode, \"battery\": 60, \"vrr\": \"full\"}}")" ok
    keep
    check "on mains it has the chosen rate" "$(own)" "165 1 1280 0"
    check "and Hyprland is told of the variable one" "$(grep -c 'eDP-1.*vrr = 2 ' "$rules")" 1

    plugged false; sleep 1
    check "a moment after the plug is out nothing has changed" "$(rate)" 165
    sleep 4
    check "then the rate is lower and all else as before" "$(own)" "60 1 1280 0"
    check "with no question" "$(titles)" ""
    before=$(written)
    for _ in 1 2 3 4; do plugged true; sleep 0.4; plugged false; sleep 0.4; done
    sleep 4
    check "a loose plug changes nothing" "$(rate) $(written)" "60 $before"

    end_shell; start_shell
    check "a shell that starts on battery sets nothing anew" "$(rate) $(written)" "60 $before"
    end_shell; plugged true; start_shell
    check "one that starts on mains goes up again" "$(rate)" 165
    plugged false; sleep 5
    hyprctl output remove eDP-1 > /dev/null; sleep 1; hyprctl output create headless eDP-1 > /dev/null; sleep 6
    check "a screen that comes back on battery has the lower rate" "$(rate)" 60

    hyprctl dispatch 'hl.dsp.dpms({ action = "off" })' > /dev/null; sleep 0.5
    plugged true; sleep 5
    check "the plug leaves dark screens dark" "$(hyprctl monitors -j | jq -c '[.[].dpmsStatus] | unique')" "[false]"
    hyprctl dispatch 'hl.dsp.dpms({ action = "on" })' > /dev/null; sleep 1
    check "and on mains it has the chosen rate" "$(rate)" 165

    check "a change of the variable rate is tried" \
        "$(ask "{\"eDP-1\": {$mode, \"battery\": 60, \"vrr\": \"always\"}}")" ok
    sleep 1.5
    check "and in use" "$(grep -c 'eDP-1.*vrr = 1 ' "$rules")" 1
    sleep 16
    check "without an answer it goes back" "$(grep -c 'eDP-1.*vrr = 2 ' "$rules") $(rate)" "1 165"

    ask "{\"eDP-1\": {$mode, \"battery\": 90}}" > /dev/null; keep
    plugged false; sleep 5
    check "a rate that the panel does not have is not used" "$(rate)" 165
    check "no mistakes in the config" "$(hyprctl configerrors | tr -d '\n')" ""
    upower_end
    end_shell
    rm -r "$made"
}

case "${1:-}" in
    trial | main | locked | stay | lost | refresh) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
