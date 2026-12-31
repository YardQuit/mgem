#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks Suspend, Restart and Shut down in a real MGEM session:
#   computer.sh suspend    at once, and locked before as the settings say
#   computer.sh restart    asked about first, taken on by logind, then the session ends
#   computer.sh shutdown   the same by a key
#   computer.sh refused    others, what holds a shutdown off, and a no from logind: nothing is closed
#   computer.sh hidden     what logind says cannot be done is not in the menu
#   computer.sh looks      pictures of the menu and of the question, light and dark
# systemctl, busctl, loginctl and gdbus are stand-ins: nothing goes to sleep, restarts or shuts down. Runs
# inside a session on a screen of 1280 x 720 at scale 1, started by "dev session".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export STAND=/tmp/stand
mkdir -p "$STAND/bin"
: > "$STAND/calls"
: > "$STAND/login"

cat > "$STAND/bin/busctl" <<'SH'
#!/bin/sh
alive() { hyprctl activeworkspace 2> /dev/null | grep -q '^workspace ' && echo there || echo gone; }
case "$*" in
    *ScheduleShutdown*)
        for at; do :; done
        what=$(echo "$*" | sed 's/.* st \([a-z]*\) .*/\1/')
        echo "shutdown $what in $(( (at - $(date +%s%6N)) / 1000000 )) session $(alive)" >> "$STAND/calls"
        [ ! -e "$STAND/denied" ] || { echo "Call failed: Access denied" >&2; exit 1; } ;;
    *ListInhibitors*)
        [ ! -e "$STAND/deaf" ] || exit 1
        echo "{\"type\":\"a(ssssuu)\",\"data\":[[$(cat "$STAND/inhibitors" 2> /dev/null)]]}" ;;
    *Can*)
        for one; do :; done
        echo "asked $one" >> "$STAND/calls"
        echo "{\"type\":\"s\",\"data\":[\"$(cat "$STAND/$one" 2> /dev/null || echo yes)\"]}" ;;
    *) exit 1 ;;
esac
SH
cat > "$STAND/bin/loginctl" <<'SH'
#!/bin/sh
case "$1" in
    list-sessions) echo "1 $(id -u) me"; [ ! -e "$STAND/other" ] || echo "2 4242 anna" ;;
    show-session)
        if [ "$2" = 2 ]; then printf 'User=4242\nName=anna\nClass=user\nState=online\n'
        else printf 'User=%s\nName=me\nClass=user\nState=active\n' "$(id -u)"; fi ;;
    *) exit 1 ;;
esac
SH
cat > "$STAND/bin/systemctl" <<'SH'
#!/bin/sh
case "$*" in
    *suspend*)
        echo "$* locked $(hyprctl -j locked | jq .locked)" >> "$STAND/calls"
        [ ! -e "$STAND/denied" ] || { echo "Call to Suspend failed: Access denied" >&2; exit 1; } ;;
esac
SH
cat > "$STAND/bin/gdbus" <<'SH'
#!/bin/sh
case "$*" in *login1*) ;; *) exec /usr/bin/gdbus "$@" ;; esac
echo "The name org.freedesktop.login1 is owned by :1.1"
exec tail ---disable-inotify -s 0.1 -n 0 -f "$STAND/login"
SH
chmod +x "$STAND"/bin/*

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
running() { hyprctl activeworkspace 2> /dev/null | grep -c '^workspace '; }
locked() { hyprctl -j locked | jq -r .locked; }
unlock() { type "open sesame" -k Return; sleep 1; }
# What was asked of the stand-ins, without the questions of what can be done.
done_() { grep -v '^asked ' "$STAND/calls" | paste -sd ';'; }
set_to() { echo "$1" > ~/.config/mgem/settings.json; sleep 0.4; }
picture() { grim "/mgem/.project/tools/check/tmp-computer-$1.png" 2> /dev/null; }
# The line of the Desk menu that is this many from its end.
choose() {
    local keys=()
    for _ in $(seq "$1"); do keys+=(-k Up); done
    point 30 14; click; sleep 0.4; type "${keys[@]}" -k Return; sleep 1.2
}
ask() { quickshell ipc --path /usr/share/mgem/apps/shell.qml call power choose "$1" > /dev/null; sleep 1.2; }

start() {
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' 2> /dev/null < "$process/cmdline" | grep -q 'apps/shell.qml'; then kill "${process#/proc/}"; fi
    done
    sleep 0.5
    # Also without the stand-ins there is no system bus to ask.
    local env="PATH=$STAND/bin:$PATH STAND=$STAND XDG_SESSION_ID=22 DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nowhere"
    hyprctl eval "hl.exec_cmd('env $env mgem-shell > /tmp/shell.log 2>&1')" > /dev/null
    sleep 2.5
    # Nothing is pressed unless it is the stand-ins that mgem-shell calls.
    if [ "$(grep -c '^asked Can' "$STAND/calls")" != 3 ]; then
        echo "FAIL mgem-shell does not call the stand-ins"; cat /tmp/shell.log; exit 1
    fi
}
set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0, "sleepLocks": false }'
start

suspend() {
    choose 5
    check "Suspend sleeps at once, without a question" "$(done_) $(titles)" "suspend --no-ask-password locked false "
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0, "sleepLocks": true }'
    : > "$STAND/calls"
    choose 5; sleep 1
    check "it is locked before" "$(done_)" "suspend --no-ask-password locked true"
    unlock
    : > "$STAND/calls"; echo challenge > "$STAND/CanSuspend"
    point 30 14; click; sleep 0.5; type -k Escape; sleep 0.5
    ask suspend
    check "where polkit asks first, nothing is in its way" "$(done_) $(locked)" "suspend locked false false"
    echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)" >> "$STAND/login"
    sleep 2
    check "and it is locked when the computer goes to sleep" "$(locked)" true
    echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)" >> "$STAND/login"
    sleep 1; unlock
    touch "$STAND/denied"
    ask suspend; sleep 0.5
    check "a no is told" "$(titles)" Suspend
}

# Asks for a restart or a shutdown and answers, with what has to hold on the way.
ends() { # logind's word, the title of the question, command that asks
    hyprctl eval 'hl.exec_cmd("mgem-files")' > /dev/null; sleep 1.5
    $3
    check "$2 asks first" "$(titles)|$(done_)" "Home/ $2|"
    picture "$1"
    type -k Escape; sleep 0.5
    check "Escape does nothing" "$(titles)|$(done_)" "Home/|"
    $3
    type -k Return; sleep 2
    check "logind takes it on while the session is there, then the session ends" "$(done_) $(running)" \
        "shutdown $1 in 4 session there 0"
}
restart() {
    ends reboot Restart "choose 2"
}
shutdown() {
    # Without this Hyprland does not find the keys of the made-up keyboard. In a file, as a new key reads all again.
    echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 1
    echo '{ "keys": { "shut_down": ["SUPER + F9"] } }' > ~/.config/mgem/shortcuts.json; sleep 1.5
    check "the key is bound" "$(hyprctl -j binds | jq -r '.[] | select(.description == "mgem: shut_down") | .key')" F9
    ends poweroff "Shut down" "press"
}
press() { type -M logo -k F9 -m logo; sleep 1.2; }

# What is told in place of the question. A Return closes it, and asks nothing of logind.
told() { # what is checked, title
    check "$1" "$(titles)|$(done_)" "Home/ $2|"
    type -k Return; sleep 0.5
    check "and nothing is closed" "$(titles)|$(done_)|$(running)" "Home/||1"
}
refused() {
    hyprctl eval 'hl.exec_cmd("mgem-files")' > /dev/null; sleep 1.5
    touch "$STAND/other"
    ask reboot; picture others
    told "another person is logged in" Restart
    rm "$STAND/other"
    echo '["shutdown","PackageKit","An update","block",0,7]' > "$STAND/inhibitors"
    ask poweroff
    told "something holds it off" "Shut down"
    rm "$STAND/inhibitors"
    touch "$STAND/deaf"
    ask reboot
    told "logind does not answer" Restart
    rm "$STAND/deaf"
    ask reboot
    touch "$STAND/other"
    type -k Return; sleep 1.5
    told "one who comes while the question is open" Restart
    rm "$STAND/other"
    touch "$STAND/denied"
    ask poweroff
    type -k Return; sleep 1.5
    check "logind says no" "$(titles)|$(done_)|$(running)" "Home/ Shut down|shutdown poweroff in 4 session there|1"
    type -k Return; sleep 0.5
    check "and the session goes on" "$(titles)|$(running)" "Home/|1"
}

hidden() {
    echo na > "$STAND/CanSuspend"; echo no > "$STAND/CanReboot"; echo challenge > "$STAND/CanPowerOff"
    # The menu asks again as it opens.
    point 30 14; click; sleep 0.8; picture hidden; type -k Escape; sleep 0.5
    choose 1
    check "Shut down is there where polkit asks" "$(titles)" "Shut down"
    type -k Escape; sleep 0.5
    choose 2
    check "no Restart between it and Log out" "$(titles)" "Log out"
    type -k Escape; sleep 0.5
    choose 4
    check "no Suspend between Reload MGEM and Lock screen" "$(locked) $(done_)" "true "
}

looks() {
    for dark in false true; do
        set_to "{ \"mainsDim\": 0, \"mainsOff\": 0, \"lockAfter\": 0, \"dark\": $dark }"
        sleep 1.5
        point 30 14; click; sleep 0.8; picture "menu-$dark"; type -k Escape; sleep 0.5
        ask reboot; picture "question-$dark"; type -k Escape; sleep 0.5
    done
    check "nothing was asked of logind" "$(done_)" ""
}

case "${1:-}" in
    suspend | restart | shutdown | refused | hidden | looks) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
