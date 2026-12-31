#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks Suspend, Restart and Shut down in a real MGEM session:
#   computer.sh suspend    at once, and locked before as the settings say
#   computer.sh restart    asked about first, taken on by logind, then the session ends
#   computer.sh shutdown   the same by a key
#   computer.sh refused    others, what holds a shutdown off, and a no from logind: nothing is closed
#   computer.sh hidden     what logind says cannot be done is not in the menu
#   computer.sh slow       a logind that is slow to answer, or does not
#   computer.sh answered   what can go wrong once the question was answered
#   computer.sh closed     a Return after the question was closed
#   computer.sh password   no key does anything while a password is asked for
#   computer.sh looks      pictures of the menu and of the question, light and dark
# systemctl, busctl, loginctl, pkcheck and gdbus are stand-ins: nothing goes to sleep, restarts or shuts down. Runs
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
        # logind has polkit ask for a password here, when it was not given to this very process before.
        if [ -e "$STAND/password" ] && [ "$(cat "$STAND/permitted" 2> /dev/null)" != $$ ]; then sleep 8; fi
        echo "$*" | sed 's/.*--timeout=\([0-9]*\).*/\1/' > "$STAND/limit"
        # A logind that hangs: busctl gives up when its limit is over.
        if [ -e "$STAND/hangs" ]; then
            sleep "$(cat "$STAND/limit")"; echo "Call failed: Connection timed out" >&2; exit 1
        fi
        for at; do :; done
        what=$(echo "$*" | sed 's/.* st \([a-z]*\) .*/\1/')
        echo "shutdown $what in $(( (at - $(date +%s%6N)) / 1000000 )) session $(alive)" >> "$STAND/calls"
        [ ! -e "$STAND/denied" ] || { echo "Call failed: Access denied" >&2; exit 1; } ;;
    *ListInhibitors*)
        [ ! -e "$STAND/deaf" ] || exit 1
        sleep "$(cat "$STAND/late" 2> /dev/null || echo 0)"
        echo "{\"type\":\"a(ssssuu)\",\"data\":[[$(cat "$STAND/inhibitors" 2> /dev/null)]]}" ;;
    *Can*)
        for one; do :; done
        echo "asked $one" >> "$STAND/calls"
        echo "{\"type\":\"s\",\"data\":[\"$(cat "$STAND/$one" 2> /dev/null || echo yes)\"]}" ;;
    *) exit 1 ;;
esac
SH
cat > "$STAND/bin/pkcheck" <<'SH'
#!/bin/sh
case "$*" in
    *--allow-user-interaction*) ;;
    # Whether the permission holds now: not where the rule keeps nothing.
    *) [ ! -e "$STAND/nokeep" ]; exit $(( $? * 2 )) ;;
esac
echo "$2" >> "$STAND/asked_for"
if [ -e "$STAND/dismissed" ]; then echo "Authentication request was dismissed." >&2; exit 3; fi
while [ "$1" != --process ]; do shift; done
[ ! -e "$STAND/password" ] || sleep 8
echo "$2" > "$STAND/permitted"
SH
cat > "$STAND/bin/loginctl" <<'SH'
#!/bin/sh
session() { printf 'Id=%s\nUser=%s\nName=%s\nClass=user\nState=active\n' "$1" "$2" "$3"; }
case "$1" in
    list-sessions)
        echo "22 $(id -u) me"
        [ ! -e "$STAND/other" ] || echo "2 4242 anna"
        [ ! -e "$STAND/own" ] || echo "3 $(id -u) me" ;;
    show-session)
        if [ "$2" = 2 ]; then session 2 4242 anna; else session "$2" "$(id -u)" me; fi
        [ "$2" != 3 ] || printf 'TTY=\nRemote=yes\nRemoteHost=box\nService=sshd\n' ;;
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
# The last that the person was told or asked, as mgem-shell writes it to the journal.
said() { grep -a 'Told: ' "$log" | tail -n 1 | sed 's/.*Told: //; s/\x1b\[[0-9;]*m//g'; }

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
log=/tmp/shell.log
[ "${1:-}" = password ] || start

suspend() {
    choose 4
    check "Suspend sleeps at once, without a question" "$(done_) $(titles)" "suspend --no-ask-password locked false "
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0, "sleepLocks": true }'
    : > "$STAND/calls"
    choose 4; sleep 1
    check "it is locked before" "$(done_)" "suspend --no-ask-password locked true"
    unlock
    : > "$STAND/calls"; echo challenge > "$STAND/CanSuspend"
    # The menu has not been open since, so this is asked as the key is pressed.
    ask suspend
    check "where polkit asks first, nothing is in its way" "$(done_) $(locked)" "suspend locked false false"
    echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)" >> "$STAND/login"
    sleep 2
    check "and it is locked when the computer goes to sleep" "$(locked)" true
    echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)" >> "$STAND/login"
    sleep 1; unlock
    touch "$STAND/denied"
    echo inhibitor-blocked > "$STAND/CanSuspend"
    ask suspend; sleep 0.5
    check "a no is told" "$(titles)|$(said)|$(locked)" \
        "Suspend|Suspend: The computer could not be suspended. | Call to Suspend failed: Access denied|false"
}

# Asks for a restart or a shutdown and answers, with what has to hold on the way.
ends() { # logind's word, the title of the question, command that asks, seconds that the answer may take
    hyprctl eval 'hl.exec_cmd("mgem-files")' > /dev/null; sleep 1.5
    $3
    check "$2 asks first" "$(titles)|$(done_)" "Home/ $2|"
    picture "$1"
    type -k Escape; sleep 0.5
    check "Escape does nothing" "$(titles)|$(done_)" "Home/|"
    $3
    type -k Return; sleep "${4:-2}"
    check "logind takes it on while the session is there, then the session ends" "$(done_) $(running)" \
        "shutdown $1 in 4 session there 0"
}
# Has the question show the hidden windows.
show_hidden() {
    local x y; read -r x y < <(hyprctl -j activewindow | jq -r '"\(.at[0] + 60) \(.at[1] + .size[1] - 30)"')
    point "$x" "$y"; click; sleep 0.8
}
# A question that was closed takes no answer from a Return that comes later.
closed() {
    local nothing="|1"
    choose 2
    check "Restart... asks on an empty desktop" "$(titles)" Restart
    type -k Escape; sleep 1.5; type -k Return; sleep 1.5
    check "a Return after Escape schedules nothing" "$(done_)|$(running)" "$nothing"
    hyprctl eval 'hl.exec_cmd("mgem-files")' > /dev/null; sleep 1.5
    hyprctl eval 'mgem.hiding.hide()' > /dev/null; sleep 0.8
    choose 2; show_hidden
    type -k Return; sleep 1.5
    check "nor does one after Show hidden" "$(titles)|$(done_)|$(running)" "Home/|$nothing"
}
# The question before a restart or a shutdown, $1, tells of a hidden window as the one before logging out does.
hidden_told() {
    hyprctl eval 'hl.exec_cmd("mgem-files")' > /dev/null; sleep 1.5
    hyprctl eval 'mgem.hiding.hide()' > /dev/null; sleep 0.8
    ask "$1"
    check "a hidden window is told of" "$(said | grep -c 'One window is hidden\.')" 1
    show_hidden
    local hidden='[.[] | select(.workspace.name == "special:mgem-hidden")] | length'
    check "and shown when asked to, with nothing else done" \
        "$(titles)|$(hyprctl -j clients | jq "$hidden")|$(done_)" "Home/|0|"
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.5
}
restart() {
    hidden_told reboot
    # polkit asks for a password, which takes 8 seconds to be given.
    touch "$STAND/password"
    # The person's own session over ssh is named, and holds nothing off.
    touch "$STAND/own"
    ends reboot Restart "choose 2" 10
    check "the question names the other session" "$(said)" "Restart: Restart the computer now? Programs are closed, \
and what is not saved in them is lost. | Also logged in as you: ssh from box. That ends too."
    check "the permission is asked for that alone" "$(cat "$STAND/asked_for")" org.freedesktop.login1.reboot
}
shutdown() {
    # Without this Hyprland does not find the keys of the made-up keyboard. In a file, as a new key reads all again.
    echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null; sleep 1
    echo '{ "keys": { "shut_down": ["SUPER + F9"] } }' > ~/.config/mgem/shortcuts.json; sleep 1.5
    check "the key is bound" "$(hyprctl -j binds | jq -r '.[] | select(.description == "mgem: shut_down") | .key')" F9
    ends poweroff "Shut down" "press"
    check "the permission is asked for that alone" "$(cat "$STAND/asked_for")" org.freedesktop.login1.power-off
}
press() { type -M logo -k F9 -m logo; sleep 1.2; }

# What is told in place of the question. A Return closes it, and asks nothing of logind.
told() { # what is checked, title, the reasons
    local kept="restarted"
    [ "$2" = Restart ] || kept="shut down"
    check "$1" "$(titles)|$(said)|$(done_)" "Home/ $2|$2: The computer is not $kept, and nothing was closed. | $3|"
    type -k Return; sleep 0.5
    check "and nothing is closed" "$(titles)|$(done_)|$(running)" "Home/||1"
}
refused() {
    hyprctl eval 'hl.exec_cmd("mgem-files")' > /dev/null; sleep 1.5
    touch "$STAND/other"
    ask reboot; picture others
    told "another person is logged in" Restart "Also logged in: anna"
    rm "$STAND/other"
    echo '["shutdown","PackageKit","An update","block",0,7]' > "$STAND/inhibitors"
    ask poweroff
    told "something holds it off" "Shut down" \
        "PackageKit (process 7) holds it off: An update | End what holds it off first."
    rm "$STAND/inhibitors"
    touch "$STAND/deaf"
    ask reboot
    told "logind does not answer" Restart "logind does not answer."
    rm "$STAND/deaf"
    ask reboot
    touch "$STAND/other"
    type -k Return; sleep 1.5
    told "one who comes while the question is open" Restart "Also logged in: anna"
    rm "$STAND/other"
    touch "$STAND/denied"
    ask poweroff
    type -k Return; sleep 1.5
    check "logind says no" "$(titles)|$(said)|$(done_)|$(running)" "Home/ Shut down|Shut down: The computer is not \
shut down, and nothing was closed. | logind refuses: Access denied|shutdown poweroff in 4 session there|1"
    type -k Return; sleep 0.5
    check "and the session goes on" "$(titles)|$(running)" "Home/|1"
}

slow() {
    echo 12 > "$STAND/late"
    ask reboot
    check "it says that it is asking" "$(titles)|$(said)" \
        "Restart|Restart: Asking the system whether the computer can be restarted..."
    ask poweroff; sleep 4
    check "after 5 seconds it gives up, on what was chosen last" "$(titles)|$(said)|$(done_)" \
        "Shut down|Shut down: The computer is not shut down, and nothing was closed. | logind does not answer.|"
    type -k Return; sleep 0.5
    echo 3 > "$STAND/late"
    ask reboot
    ask poweroff; sleep 2
    check "the last choice is asked about" "$(titles)|$(said)" "Shut down|Shut down: Shut down the computer now? \
Programs are closed, and what is not saved in them is lost."
    type -k Escape; sleep 0.5
    ask reboot
    type -k Escape; sleep 3
    check "closing the window lets go of it" "$(titles)|$(done_)" "|"
}

# What can go wrong once the question was answered. Nothing may be scheduled, or the person is told.
answered() {
    hyprctl eval 'hl.exec_cmd("mgem-files")' > /dev/null; sleep 1.5
    ask reboot
    echo 3 > "$STAND/late"
    type -k Return; sleep 1.5
    check "a slow second look is seen" "$(titles)|$(said)" \
        "Home/ Restart|Restart: Asking the system whether the computer can be restarted..."
    type -k Escape; sleep 4
    check "closing it then schedules nothing" "$(titles)|$(done_)|$(cat "$STAND/asked_for" 2> /dev/null)|$(running)" \
        "Home/|||1"
    rm "$STAND/late"
    local kept="The computer is not restarted, and nothing was closed."
    touch "$STAND/dismissed"
    ask reboot
    type -k Return; sleep 1.5
    check "a password that is not given" "$(said)|$(done_)|$(running)" \
        "Restart: $kept | It was not allowed: Authentication request was dismissed.||1"
    type -k Return; sleep 0.5
    rm "$STAND/dismissed"
    touch "$STAND/hangs"
    ask reboot
    type -k Return; sleep 1.5
    check "a wait after the yes is seen, and that it can no longer be stopped" "$(said)|$(cat "$STAND/limit")" \
        "Restart: The system has been told to restart the computer, and has not answered yet. Closing this window \
stops nothing.|5"
    sleep 5
    check "and ends after 5 seconds" "$(said)|$(running)" "Restart: $kept | logind does not answer.|1"
    type -k Return; sleep 0.5
    rm "$STAND/hangs"
    # There logind may ask for the password, and gets the time for that.
    touch "$STAND/nokeep" "$STAND/denied"
    ask reboot
    type -k Return; sleep 1.5
    check "where polkit keeps nothing logind is waited for longer" "$(cat "$STAND/limit")|$(said)" \
        "120|Restart: $kept | logind refuses: Access denied"
}

# A password prompt over the session: no key may open anything behind it, nor send the computer to sleep.
password() {
    export PATH="$STAND/bin:$PATH" XDG_SESSION_ID=22
    . /mgem/tests/made_up_system.sh
    log="$state/shell.log"
    sleep 2.5
    if [ "$(grep -c '^asked Can' "$STAND/calls")" != 3 ]; then
        echo "FAIL mgem-shell does not call the stand-ins"; exit 1
    fi
    echo "Set the clock" > "$state/ask"; sleep 1.5
    ask reboot; ask suspend
    check "the keys do nothing while a password is asked for" "$(said)|$(done_)" "|"
    type "open sesame" -k Return; sleep 1
    check "and nothing comes up after it" "$(titles)|$(done_)" "|"
    ask reboot
    check "but then they do" "$(titles)" Restart
    type -k Escape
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
    choose 3
    check "no Suspend between Lock screen and Log out" "$(locked) $(done_)" "true "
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
    suspend | restart | shutdown | refused | hidden | slow | answered | closed | password | looks) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
