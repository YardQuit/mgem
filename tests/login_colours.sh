#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that the login screen has the colours of the person who is chosen there:
#   login_colours.sh system   what the real AccountsService keeps, of whom and for how long. As root, in "dev root"
#   login_colours.sh handed   mgem-shell hands them over, follows each change, and takes them away
#   login_colours.sh mistakes a file of settings that cannot be used changes nothing at the login screen
#   login_colours.sh screen   the login screen with two people, one light and one dark, and somebody else
#   login_colours.sh slow     an AccountsService that says nothing, and none at all
#   login_colours.sh steps    the lock screen and the start of a dark desktop do not go by way of light
# All but the first run inside a session, started by "dev session" with LIMIT=110. They need the helpers built.
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi; }
wait_for() { local _; for _ in $(seq "$1"); do "${@:2}" && return; sleep 0.1; done; echo "FAIL waited for: ${*:2}"; failed=1; return 1; }
here="$(realpath "$(dirname "${BASH_SOURCE[0]}")/..")"

system() {
    [ "$(id -u)" = 0 ] || { echo "This is for the root of a container." >&2; exit 2; }
    local accounts=org.freedesktop.Accounts kept=/var/lib/AccountsService/users daemon
    mkdir -p /run/dbus /usr/share/accountsservice/interfaces
    cp "$here/session/org.mgem.LoginScreen.xml" /usr/share/dbus-1/interfaces/
    # As packaging/mgem.spec has it.
    ln -s ../../dbus-1/interfaces/org.mgem.LoginScreen.xml /usr/share/accountsservice/interfaces/
    dbus-daemon --system --fork
    on_bus() { busctl --list 2> /dev/null | grep -q "^$1 .* [0-9]"; }
    /usr/lib/polkit-1/polkitd --no-debug > /dev/null 2>&1 &
    wait_for 100 on_bus org.freedesktop.PolicyKit1
    begin() { /usr/libexec/accounts-daemon 2> /dev/null & daemon=$!; wait_for 100 on_bus "$accounts"; }
    useradd -u 1501 -c "Anna Lind" anna; useradd -u 1502 -c "Bo Ek" bo; useradd -u 1503 -c "Cy Alm" cy
    begin

    as() { setpriv --reuid="$1" --regid="$1" --clear-groups "${@:2}"; }
    hand() { as "$1" sh "$here/qml/Mgem/Programs/login.sh" "${@:2}" 2>&1; }
    # By hand, as anyone can: for whom, the type and the values.
    set_by() {
        as "$1" busctl --system --allow-interactive-authorization=no call "$accounts" "/org/freedesktop/Accounts/User$2" \
            org.freedesktop.DBus.Properties Set ssv org.mgem.LoginScreen Colours "${@:3}" > /dev/null 2>&1 && echo taken || echo refused
    }
    # What the login screen gets: the full name of each who has colours, with the numbers.
    shown() {
        # It ends with its input, and may have said nothing by then.
        sleep 0.7 | as 65534 "$here/dist/helpers/mgem-greeter-login" /nonexistent | head -n 1 |
            jq -r '.people as $all | [.colours[] | . as $one | ($all[] | select(.id == $one.id).name) + " " + (.numbers | join(","))] | join("; ")'
    }
    check "nobody has any at first" "$(shown)" ""
    hand 1501
    check "with nothing kept, none to take away leaves no trace" "$(ls "$kept")" ""
    check "a person hands them over without a password" "$(hand 1501 1 2 3 4 5 6 7)" ""
    hand 1502 8 9 10 11 12 13 14
    check "the login screen has those of both" "$(shown)" "Anna Lind 1,2,3,4,5,6,7; Bo Ek 8,9,10,11,12,13,14"
    hand 1501 7 6 5 4 3 2 1
    check "a change takes the place of what was there" "$(shown | cut -d ";" -f 1)" "Anna Lind 7,6,5,4,3,2,1"

    eight=(1501 0 0 0 0 0 0 0)
    check "nobody changes those of another" "$(set_by 1502 1501 "(uuuuuuuu)" "${eight[@]}") $(shown | cut -d ";" -f 1)" "refused Anna Lind 7,6,5,4,3,2,1"
    check "text is not kept" "$(set_by 1502 1502 s /etc/shadow)" refused
    check "nor a list, which has no end" "$(set_by 1502 1502 au 9 1502 1 2 3 4 5 6 7 8)" refused
    check "nor one more number" "$(set_by 1502 1502 "(uuuuuuuuu)" 1502 1 2 3 4 5 6 7 8)" refused
    check "there is as much as before" "$(shown)" "Anna Lind 7,6,5,4,3,2,1; Bo Ek 8,9,10,11,12,13,14"
    check "what is no colour is kept, and not shown" "$(set_by 1502 1502 "(uuuuuuuu)" 1502 4294967295 2 3 4 5 6 7) $(shown)" "taken Anna Lind 7,6,5,4,3,2,1"
    check "nor what is said of another number" "$(set_by 1502 1502 "(uuuuuuuu)" 1501 1 2 3 4 5 6 7) $(shown)" "taken Anna Lind 7,6,5,4,3,2,1"

    # What is kept lies where only root can look and write, so nobody can put a link or a pipe there.
    check "the folder is root's alone" "$(stat -c %a:%U "$kept")" 700:root
    check "and is small" "$([ "$(stat -c %s "$kept/anna")" -lt 400 ] && echo small)" small
    hand 1502 1 1 1 1 1 1 1; hand 1501
    check "taken away, nothing of them is left" "$(shown) $(grep -h '^Colours' "$kept/anna")" "Bo Ek 1,1,1,1,1,1,1 Colours=(0, 0, 0, 0, 0, 0, 0, 0)"
    hand 1501 1 2 3 4 5 6 7
    kill "$daemon"; wait "$daemon" 2> /dev/null; begin
    check "they are there after a restart" "$(shown)" "Anna Lind 1,2,3,4,5,6,7; Bo Ek 1,1,1,1,1,1,1"

    userdel -r anna 2> /dev/null; useradd -u 1501 -c "Di Lund" di; sleep 2
    check "who gets the number of an account that is gone gets no colours" "$(shown)" "Bo Ek 1,1,1,1,1,1,1"
    userdel -r bo 2> /dev/null; sleep 2; useradd -u 1502 -c "Bo Ek" bo; sleep 2
    check "nor who gets the name and the number" "$(shown)" ""
    hand 1503 1 2 3 4 5 6 7
    userdel -r cy 2> /dev/null; sleep 2; useradd -u 1504 -c "Cy Alm" cy; sleep 2
    check "nor who gets the name" "$(shown)" ""
    # With AccountsService not running nothing tells it that the account was another meanwhile.
    hand 1504 1 2 3 4 5 6 7
    kill "$daemon"; wait "$daemon" 2> /dev/null
    userdel -r cy 2> /dev/null; useradd -u 1505 -c "Cy Alm" cy; begin
    check "nor who gets the name while AccountsService is not running" "$(shown)" ""
}

# A bus in the place of the system's, with the made-up AccountsService on it.
made_up_bus() {
    work="$(mktemp -d)"
    dbus-daemon --session --nofork --print-address=3 3> "$work/address" > /dev/null 2>&1 &
    wait_for 50 test -s "$work/address"
    DBUS_SYSTEM_BUS_ADDRESS="$(cat "$work/address")"
    export DBUS_SYSTEM_BUS_ADDRESS
}
made_up_accounts() {
    "$here/tests/made_up_colours.py" "$work" 2> "$work/log" &
    wait_for 50 sh -c 'busctl --system --list 2> /dev/null | grep -q "^org.freedesktop.Accounts "'
}
# Prints the numbers of the processes whose command line has this in it.
running() {
    local process
    for process in /proc/[0-9]*; do
        { tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null | grep -q -- "$1" && echo "${process#/proc/}"
    done
}
# Takes pictures of a display as fast as it can until the file "enough" is there, and writes down what
# colours_in says of each.
watch_display() { # display, file
    rm -f "$work/enough"
    while [ ! -e "$work/enough" ]; do
        WAYLAND_DISPLAY="$1" timeout 3 grim -t ppm - 2> /dev/null > "$work/frame.ppm" && colours_in "$work/frame.ppm" >> "$2"
    done
}
# The colour at the lower left corner, which is the desk, that of the paper just inside the window of the login screen,
# and how light the whole is, from 0 to 255.
colours_in() { # a picture as PPM
    python3 -I - "$1" <<'PY'
import re, sys
data = open(sys.argv[1], "rb").read()
head = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", data)
wide, high = int(head[1]), int(head[2])
points = data[head.end():]
def at(across, down):
    return "#" + points[(down * wide + across) * 3:][:3].hex()
print(at(9, high - 9), at(wide // 2 - 277, high // 2), sum(points[::997]) * 997 // len(points))
PY
}
desks() { cut -d " " -f 1 "$1" | uniq | paste -sd " "; }
# Whether there are pictures from before the first colour of the desk, and all are black, the window too.
black_first() {
    local lightest; lightest="$(sed '/^#000000/!Q' "$1" | cut -d " " -f 3 | sort -n | tail -n 1)"
    [ "$lightest" = 0 ] && echo black || echo "light: $lightest"
}
# Whether all pictures have the desk of the dark desktop, or are black, and none is light as a whole.
stays_dark() {
    local other; other="$(grep -v -e '^#1f4a2c' -e '^#000000' "$1" | head -n 1)"
    [ -z "$other" ] && [ "$(cut -d " " -f 3 "$1" | sort -n | tail -n 1)" -lt 110 ] && echo dark || echo "light: $other"
}
# The colours of a theme as login.sh takes them: a name of a theme and "light" or "dark".
numbers_of() {
    jq -r --arg mode "$2" --arg red "$([ "$2" = dark ] && echo "#fa7970" || echo "#c5210f")" \
        '.[$mode] | [.paper, .ink, .desk, .accent, .accentInk, .dim, $red][] | .[1:]' "$here/themes/$1.json" |
        while read -r one; do echo $((16#$one)); done | paste -sd " "
}

shell_ends() { for one in $(running bin/mgem-shell) $(running '^quickshell .*apps/shell.qml'); do kill "$one" 2> /dev/null; done; sleep 0.5; }
# What is kept of whoever runs this.
kept() { cat "$work/$(id -u)" 2> /dev/null | tr -d '(),'; }
is_kept() { [ "$(kept)" = "$*" ]; }

handed() {
    made_up_bus; made_up_accounts
    local own; own="$(id -u)"
    shell_ends
    mgem-shell > "$work/shell.log" 2>&1 &
    wait_for 100 test -s "$work/told"
    check "at the start" "$(kept)" "$own $(numbers_of green light)"
    mgem dark; wait_for 30 is_kept "$own $(numbers_of green dark)" && echo "PASS dark"
    mgem theme night; sleep 1
    # Its red is turned towards its own.
    check "another theme" "$(kept | cut -d " " -f 2-7)" "$(numbers_of night dark | cut -d " " -f -6)"
    set_settings() { jq "$1" ~/.config/mgem/settings.json > "$work/settings" && cp "$work/settings" ~/.config/mgem/settings.json; }
    set_settings '.deskColour = "#123456" | .theme = "green"'; sleep 1
    check "a desk colour of one's own" "$(kept | cut -d " " -f 4)" $((0x123456))
    local before; before="$(wc -l < "$work/told")"
    set_settings '.gap = 20'; sleep 1
    check "what has to do with no colour is not told" "$(wc -l < "$work/told")" "$before"
    set_settings '.loginColours = false'; wait_for 30 is_kept 0 0 0 0 0 0 0 0 && echo "PASS taken away"
    mgem light; sleep 1
    check "and they stay away" "$(kept)" "0 0 0 0 0 0 0 0"
    set_settings '.loginColours = true'; wait_for 30 is_kept "$own $((0xfafafa)) 0 $((0x123456)) $(numbers_of green light | cut -d " " -f 4-)" && echo "PASS back again"
    # Several in a row, while the first is still on its way.
    echo 0.4 > "$work/slow"; mgem dark; sleep 0.2; mgem theme mono; sleep 0.2; mgem theme clay; sleep 4; rm "$work/slow"
    check "the last of several changes is the one that is kept" "$(kept | cut -d " " -f 2)" "$(numbers_of clay dark | cut -d " " -f 1)"
    shell_ends; before="$(wc -l < "$work/told")"
    mkdir "$work/usual"; MGEM_USUAL="$work/usual" mgem-shell > /dev/null 2>&1 &
    sleep 5
    check "a session with the usual settings leaves them" "$([ -n "$(running '^quickshell .*apps/shell.qml')" ] && wc -l < "$work/told")" "$before"
}

mistakes() {
    made_up_bus; made_up_accounts
    local own off folder=~/.config/mgem; own="$(id -u)"; off="0 0 0 0 0 0 0 0"
    local file="$folder/settings.json" dark="$own $(numbers_of green dark)"
    write() { printf '%s' "$1" > "$work/settings" && cp "$work/settings" "$file"; }
    # What is kept after a start with these settings, and how often something was handed over.
    begin() {
        shell_ends; : > "$work/told"
        mgem-shell >> "$work/shell.log" 2>&1 &
        for _ in $(seq 100); do hyprctl -j layers | grep -q mgem-desktop && break; sleep 0.1; done
        sleep 1.5; echo "$(kept), $(wc -l < "$work/told")"
    }
    write '{"theme": "green", "dark": true, "loginColours": false}'
    begin > /dev/null; echo "(${off// /, })" > "$work/$own"
    write '{"theme": "green", "dark": true, "loginColours": false'
    check "off, and a bracket is missing" "$(begin)" "$off, 0"
    write '{"theme": "green", "dark": true, "loginColours": "no"}'
    check "off in a word that it does not know" "$(begin)" "$off, 0"
    write '{"theme": "green", "dark": true, "loginColours": true}'; wait_for 30 is_kept "$dark" && echo "PASS mended, and handed over at once"
    write '{"theme": "green", "dark": true, "loginColours": "no"}'; sleep 1
    check "a mistake while it runs" "$(kept)" "$dark"
    write '{"theme": "green", "dark": "yes", "deskColour": "#123456"}'; sleep 1
    check "a mistake in what makes the colours" "$(kept)" "$dark"
    : > "$file"; sleep 1
    check "the file is emptied" "$(kept)" "$dark"
    check "an empty file at the start" "$(begin)" "$dark, 0"
    write '{"theme": "green",, "dark": true}'
    check "one's own colours, and a comma too many" "$(begin)" "$dark, 0"
    shell_ends; write '{"theme": "night", "dark": true}'; chmod 000 "$file"
    check "a file that cannot be opened" "$(begin)" "$dark, 0"
    shell_ends; chmod 644 "$file"; chmod 000 "$folder"
    check "a folder that cannot be opened" "$(begin)" "$dark, 0"
    chmod 755 "$folder"; rm "$file"
    check "without a file all is as usual" "$(begin)" "$own $(numbers_of green light), 1"
    shell_ends
    check "mgem-shell tells of no error in its own code" "$(grep -E 'file://[^ ]*\.(qml|js)[:[]' "$work/shell.log" | sort -u | head -n 5)" ""
}

# Starts the login screen with two people on the computer, dev and Erik Berg, and says what was on its screen.
login_screen() { # the number of who logged in last, and a name for the pictures
    printf '%s\n' "dev:x:$(id -u):$(id -g):Anna Lind:/home/dev:/bin/bash" "erik:x:1777:1777:Erik Berg:/home/erik:/bin/bash" > "$work/passwd"
    mkdir -p "$work/greetd/mgem"
    printf '{"person":%s,"session":"mgem"}\n' "$1" > "$work/greetd/mgem/last.json"
    seen="$work/seen-$2"
    local known; known="$(ls "$XDG_RUNTIME_DIR" | grep -x 'wayland-[0-9]*')"
    bwrap --dev-bind / / --bind "$work/passwd" /etc/passwd --tmpfs /var/lib --bind "$work/greetd" /var/lib/greetd \
        /usr/share/mgem/greeter/start > "$work/start.log" 2>&1 & start=$!
    is_new() { display="$(ls "$XDG_RUNTIME_DIR" | grep -x 'wayland-[0-9]*' | grep -vxF "$known")"; [ -n "$display" ]; }
    wait_for 200 is_new || exit 1
    watch_display "$display" "$seen" & watcher=$!
    wait_for 200 is_shown
    sleep 1.5
}
is_shown() { compgen -G "$XDG_RUNTIME_DIR/mgem-greeter.*/shown" > /dev/null; }
login_ends() { touch "$work/enough"; wait "$watcher"; kill "$start"; wait "$start" 2> /dev/null; sleep 1; }
type_in() { WAYLAND_DISPLAY="$display" wtype -s 300 "$@" -s 300; sleep 0.8; }
now() { # the desk and the paper of the window now; the picture is kept under this name
    WAYLAND_DISPLAY="$display" grim "$here/.project/tools/check/tmp-colours-$1.png"
    WAYLAND_DISPLAY="$display" grim -t ppm "$work/now.ppm"; colours_in "$work/now.ppm" | cut -d " " -f 1,2
}
is_one_of() { [[ " $2 " == *" $1 "* ]] && echo yes || echo "$1"; }

screen() {
    made_up_bus; made_up_accounts
    local own; own="$(id -u)"
    keep() { local list="${*:2}"; echo "($1, ${list// /, })" > "$work/$1"; }
    keep "$own" $(numbers_of green dark); keep 1777 $(numbers_of clay light)
    local dark clay usual
    dark="$(jq -r '.dark | .desk + " " + .paper' "$here/themes/green.json")"
    clay="$(jq -r '.light | .desk + " " + .paper' "$here/themes/clay.json")"
    usual="$(jq -r '.light | .desk + " " + .paper' "$here/themes/green.json")"
    # Slow enough for pictures of the time before they are known.
    echo 0.4 > "$work/slow"
    login_screen "$own" dark
    rm "$work/slow"
    check "the dark colours of who logged in last" "$(now dark)" "$dark"
    check "and nothing light before" "$(black_first "$seen"), $(stays_dark "$seen")" "black, dark"
    type_in -k Escape
    check "they stay while the list is there" "$(now list)" "$dark"
    type_in -k Down -k Return
    check "another person is chosen, with light ones" "$(now light)" "$clay"
    type_in -k Escape; type_in -k Down -k Down -k Return
    check "somebody else has the usual ones" "$(now else)" "$usual"
    type_in "dev" -k Return
    check "also with the login name of someone who has others" "$(now typed)" "$usual"
    login_ends
    check "nothing came before the first but black" "$(desks "$seen" | cut -d " " -f 1-2)" "#000000 #1f4a2c"
    login_screen 0 none
    check "without anyone chosen, the usual ones" "$(now none)" "$usual"
    login_ends
    # All in one colour, which would leave nothing to be read.
    keep "$own" 16777215 16777215 16777215 16777215 16777215 16777215 16777215
    login_screen "$own" white
    check "a desk of white is a desk of white" "$(now white)" "#ffffff #ffffff"
    type_in "wrong"
    check "but there is something to be seen" "$([ "$(WAYLAND_DISPLAY="$display" grim -t ppm - | tail -c +20 | od -An -v -tx1 -w3 | sort | uniq -c | wc -l)" -gt 20 ] && echo yes)" yes
    login_ends
}

slow() {
    made_up_bus; made_up_accounts
    local own; own="$(id -u)"
    echo "($own, 1, 2, 3, 4, 5, 6, 7)" > "$work/$own"
    echo 30 > "$work/slow"
    login_screen "$own" slow
    check "AccountsService says nothing, and the login screen comes in the usual colours" "$(now slow)" "#4fc36b #fafafa"
    check "after black alone" "$(desks "$seen") $(black_first "$seen")" "#000000 #4fc36b black"
    login_ends
    export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent
    login_screen "$own" nobus
    check "so it does without a bus" "$(now nobus)" "#4fc36b #fafafa"
    login_ends
}

steps() {
    work="$(mktemp -d)"
    mgem dark; sleep 2
    watch_display "$WAYLAND_DISPLAY" "$work/lock" & watcher=$!
    sleep 1; mgem-lock wait; sleep 1.5
    check "it is locked" "$(hyprctl -j locked | jq -r .locked)" true
    touch "$work/enough"; wait "$watcher"
    echo "The lock screen: $(wc -l < "$work/lock") pictures, $(desks "$work/lock")"
    check "nothing light on the way to the lock screen" "$(stays_dark "$work/lock")" dark
    type "open sesame" -k Return; sleep 1.5
    # The same desktop anew, as the login screen starts it, in a window of this one.
    shell_ends
    local known; known="$(ls "$XDG_RUNTIME_DIR" | grep -x 'wayland-[0-9]*')"
    Hyprland --config /usr/share/mgem/hypr/mgem.lua > "$work/second.log" 2>&1 & second=$!
    is_new() { display="$(ls "$XDG_RUNTIME_DIR" | grep -x 'wayland-[0-9]*' | grep -vxF "$known")"; [ -n "$display" ]; }
    wait_for 200 is_new || exit 1
    watch_display "$display" "$work/start" & watcher=$!
    sleep 7; touch "$work/enough"; wait "$watcher"
    WAYLAND_DISPLAY="$display" grim "$here/.project/tools/check/tmp-colours-start.png"
    echo "The start: $(wc -l < "$work/start") pictures, $(desks "$work/start")"
    check "the desk is dark at the end" "$(tail -n 1 "$work/start" | cut -d " " -f 1)" "#1f4a2c"
    check "nothing light on the way to the desktop" "$(stays_dark "$work/start")" dark
    kill "$second"
}

case "${1:-}" in system | handed | mistakes | screen | slow | steps) "$1" ;; *) sed -n '4,11s/^# //p' "$0" >&2; exit 2 ;; esac
for one in $(jobs -p); do kill "$one" 2> /dev/null; done
exit "$failed"
