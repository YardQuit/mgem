#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that the menu bar and the desktop can be started again:
#   reload.sh menu      from the Desk menu, and what is kept
#   reload.sh broken    a shell that hangs, has ended or does without applets
#   reload.sh password  not while a password is asked for
#   reload.sh waits     nor while screens are on trial or the screen is locked
#   reload.sh copies    nor while the desktop copies files, but while a file window does
#   reload.sh stuck     a shell that cannot be ended
#   reload.sh hangs     an applet with which the new shell hangs too
# "power.sh reload" tests that the computer does not sleep unlocked meanwhile. Runs inside a session on
# a screen of 1280 x 720 at scale 1, started by "dev session", which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
# As Hyprland gives it to the programs that it starts.
export XDG_CURRENT_DESKTOP=MGEM:Hyprland

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
shells() { # the numbers of the shells; with an argument, sends them a signal
    local process
    for process in /proc/[0-9]*; do
        [ "$(tr '\0' ' ' < "$process/cmdline")" = "quickshell --no-detailed-logs --path /usr/share/mgem/apps/shell.qml " ] || continue
        echo "${process#/proc/}"
        [ $# = 0 ] || kill "$1" "${process#/proc/}"
    done 2> /dev/null
}
scripts() { grep -lx mgem-shell /proc/[0-9]*/comm 2> /dev/null | wc -l; }
bars() { hyprctl -j layers | grep -c '"namespace": "mgem-bar"'; }
# Whether there is one new shell, with its script and its bar.
renewed() { [ -n "$(shells)" ] && [ "$(shells)" != "$old" ] && echo "$(shells | wc -l) $(scripts) $(bars)"; }
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
picture() { grim "/mgem/.project/tools/check/tmp-reload-$1.png" 2> /dev/null; }
# Prints for how long there is no bar from now on, in milliseconds.
gap() {
    local gone=0 back=0 end=$((SECONDS + 8))
    while [ "$SECONDS" -lt "$end" ]; do
        if [ "$(bars)" = 0 ]; then
            [ "$gone" != 0 ] || gone="$(date +%s%3N)"
        elif [ "$gone" != 0 ]; then
            back="$(date +%s%3N)"; break
        fi
        sleep 0.01
    done
    echo $((back - gone))
}

menu() {
    hyprctl eval "hl.exec_cmd('kitty sh -c \"cat > /tmp/typed\"')" > /dev/null; sleep 1.5
    mgem mode grid
    echo '{"gap": 4}' > ~/.config/mgem/settings.json; sleep 1.5
    written() { stat -c %y ~/.local/state/mgem/hyprland-look.lua; }
    look="$(written)"
    # Stay awake, then Reload MGEM below it.
    point 30 14; click; type -k Up -k Up -k Up -k Up -k Up -k Up -k Up -k Return
    old="$(shells)"
    point 30 14; click; sleep 0.3; picture menu; type -k Up -k Up -k Up -k Up -k Up -k Up
    gap > /tmp/gap & type -k Return; wait $!
    sleep 1.5; picture after
    check "the Desk menu starts the shell again" "$(renewed)" "1 1 1"
    echo "The bar was gone for $(cat /tmp/gap) ms"
    check "the bar is gone for less than two seconds" "$([ "$(cat /tmp/gap)" -gt 0 ] && [ "$(cat /tmp/gap)" -lt 2000 ] && echo yes)" yes
    check "the mode stays" "$(mgem mode)" grid
    check "Hyprland is not given the usual look meanwhile" "$(written)" "$look"
    check "the computer is still kept awake" "$(cat "$XDG_RUNTIME_DIR/mgem-awake")" "$HYPRLAND_INSTANCE_SIGNATURE"
    point 640 400; type "after" -k Return -M ctrl -k d -m ctrl; sleep 0.3
    check "the window is there and has the keyboard" "$(cat /tmp/typed)" after
    point 30 14; click; type -k Up -k Up -k Up -k Up -k Up -k Up -k Up -k Return; sleep 0.3
    check "the switch in the menu was on" "$(cat "$XDG_RUNTIME_DIR/mgem-awake")" ""
    echo earlier > "$XDG_RUNTIME_DIR/mgem-awake"
    mgem reload
    point 30 14; click; type -k Up -k Up -k Up -k Up -k Up -k Up -k Up -k Return; sleep 0.3
    check "what an earlier session chose does not count" "$(cat "$XDG_RUNTIME_DIR/mgem-awake")" "$HYPRLAND_INSTANCE_SIGNATURE"
}

broken() {
    old="$(shells -STOP)"
    mgem reload; check "one that hangs is replaced" "$? $(renewed)" "0 1 1 1"
    old="$(shells -TERM)"; sleep 0.5
    check "one is ended" "$(shells)$(scripts)" 0
    mgem reload; check "and there is a new one" "$? $(renewed)" "0 1 1 1"
    old="$(shells)"
    # Of another session, with which this one has nothing to do.
    mkdir /tmp/other; printf '#!/bin/sh\nsleep 30\n:\n' > /tmp/other/mgem-shell; chmod +x /tmp/other/mgem-shell
    HYPRLAND_INSTANCE_SIGNATURE=other /tmp/other/mgem-shell & other=$!
    mgem reload & sleep 0.1; mgem reload 2> /tmp/second; second=$?; wait $!
    check "two at once are one" "$? $second $(renewed) $(cat /tmp/second)" "0 1 1 2 1 mgem: MGEM is being reloaded already."
    check "another session's is left alone" "$(kill -0 "$other" 2> /dev/null && echo there)" there
    kill "$other"
    hyprctl eval 'hl.env("MGEM_APPLETS", "/mgem/tests/applets"); hl.env("MGEM_PROBE", "ends")' > /dev/null
    shells -TERM > /dev/null; sleep 0.5; mgem reload; sleep 7
    applet() { local x; x="$(/mgem/tests/applets/where.sh 600 680)"; echo "${x#* }"; }
    check "after crashes it does without applets" "$(applet)" 0
    rm -f /tmp/probe-loaded
    mgem reload 2> /dev/null; sleep 1
    check "a reload tries them again" "$([ -e /tmp/probe-loaded ] && echo loaded)" loaded
    hyprctl eval 'hl.env("MGEM_PROBE", "stays")' > /dev/null
    # It is still crashing, so there may be no shell to stop just now.
    # shellcheck disable=SC2046
    kill $(grep -lx mgem-shell /proc/[0-9]*/comm 2> /dev/null | cut -d / -f 3)
    shells -TERM > /dev/null; sleep 0.5; mgem reload
    # Its own window closes and takes along what it has started.
    old="$(shells)"
    hyprctl eval "hl.exec_cmd('kitty mgem reload')" > /dev/null
    for _ in $(seq 500); do [ "$(bars)" != 0 ] || break; sleep 0.01; done
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 3
    check "it goes on when its terminal closes" "$(renewed)" "1 1 1"
}

# An applet that never comes to an end as it is loaded, so that the new shell hangs like the old one.
hangs() {
    hyprctl eval 'hl.env("MGEM_APPLETS", "/mgem/tests/applets"); hl.env("MGEM_PROBE", "hangs")' > /dev/null
    # Its script ends with it.
    shells -TERM > /dev/null; sleep 0.5
    hyprctl eval "hl.exec_cmd('mgem-shell')" > /dev/null; sleep 3
    answers() { timeout 2 quickshell ipc --path /usr/share/mgem/apps/shell.qml call shell watches > /dev/null 2>&1 && echo answers; }
    check "the applet hangs the menu bar" "$(answers) $([ -e /tmp/probe-loaded ] && echo loaded)" " loaded"
    said="$(mgem reload 2>&1)"
    check "it comes back without applets" "$? $(bars) $(answers) $said" \
        "0 1 answers mgem: The menu bar hung again, so it has started without applets."
    check "and the screen is not locked" "$(hyprctl -j locked | jq .locked)" false
    hyprctl eval 'hl.env("MGEM_PROBE", "")' > /dev/null
    rm -f /tmp/probe-loaded; mgem reload
    check "the next reload tries them again" "$(answers) $([ -e /tmp/probe-loaded ] && echo loaded)" "answers loaded"
}

# Stands in for a shell from before an update, which does not know of reloading.
older() {
    mkdir -p /tmp/older
    cat > /tmp/older/quickshell <<'SH'
#!/bin/sh
case "$*" in *leave) echo "Target not found." ;; *) exec /usr/bin/quickshell "$@" ;; esac
SH
    chmod +x /tmp/older/quickshell
    PATH="/tmp/older:$PATH" "$@"
}
asked="A password is being asked for. Answer that, then reload MGEM."
trial="The last change of the screens has not been answered yet."

# Reloads, which is not to happen, and checks what it says.
refused() { # what is checked, what is said
    old="$(shells)"
    said="$(mgem reload 2>&1)"
    check "$1" "$? $([ "$(shells)" = "$old" ] && echo same) $said" "1 same mgem: $2"
}

password() {
    . /mgem/tests/made_up_system.sh
    told registered > /dev/null
    echo "Set the clock" > "$state/ask"; sleep 1.2
    refused "not while a password is asked for" "$asked"
    older refused "nor with one from before an update" "$asked"
    type "open sesame" -k Return
    check "which is still taken" "$(told done | sed 's/.*,right/right/')" "right,done Set the clock"
    check "a window says why" "$(titles)" "Reload MGEM"
    hyprctl eval "hl.env('DBUS_SYSTEM_BUS_ADDRESS', '$DBUS_SYSTEM_BUS_ADDRESS')" > /dev/null
    mgem reload
    check "then it reloads, and polkit has the new one" "$? $(renewed) $(told registered)" "0 1 1 1 registered"
    echo "Read a disk" > "$state/ask"; sleep 1.2
    type "open sesame" -k Return
    check "which asks for passwords" "$(told done | sed 's/.*,right/right/')" "right,done Read a disk"
    # Its window keeps the keyboard, so nobody could type anything else.
    echo "Add a user" > "$state/ask"; sleep 1.2
    old="$(shells -STOP)"
    mgem reload
    check "one that hangs is replaced also then" "$? $(renewed) $(hyprctl -j layers | grep -c mgem-password)" "0 1 1 1 0"
    check "and nothing was allowed" "$(told registered | tr , '\n' | sort | paste -sd,)" "refused Add a user,registered"
}

waits() {
    hyprctl output create headless SECOND > /dev/null; sleep 1.5
    quickshell ipc --path /usr/share/mgem/apps/shell.qml call screens attempt \
        '{"SECOND": {"on": true, "mode": "preferred", "scale": 2, "turn": 0, "x": null, "y": null}}' > /dev/null; sleep 1.5
    refused "not while screens are on trial" "$trial"
    older refused "nor with one from before an update" "$trial"
    # The window with the reason goes first, then the question.
    type -k Escape; sleep 0.5; type -k Escape; sleep 1.5
    old="$(shells)"
    older mgem reload; check "which is replaced after the answer" "$? $(renewed)" "0 1 1 2"
    mgem-lock wait; sleep 0.5
    refused "nor while the screen is locked" "The screen is locked. Unlock it, then reload MGEM."
    shells -STOP > /dev/null
    refused "also when the shell hangs" "The screen is locked. Unlock it, then reload MGEM."
    shells -CONT > /dev/null
    check "and it is still locked" "$(hyprctl -j locked | jq -r .locked)" true
    type "open sesame" -k Return; sleep 1.5
    check "until the password" "$(hyprctl -j locked | jq -r .locked)" false
    XDG_CURRENT_DESKTOP=Hyprland refused "nor in another desktop" "This works in an MGEM session."
}

copies() {
    flock --shared "$XDG_RUNTIME_DIR/mgem-copying" sleep 60 & other=$!
    old="$(shells)"
    mgem reload; check "a copy of a file window goes on, and it reloads" "$? $(renewed) $(kill -0 "$other" && echo copies)" "0 1 1 1 copies"
    old="$(shells -STOP)"
    # A program with many files open.
    python3 -c 'import os, time; files = [os.open("/dev/null", 0) for _ in range(5000)]; time.sleep(30)' & many=$!
    sleep 0.5; SECONDS=0
    mgem reload; code=$?
    check "also when the shell hangs, in a few seconds" "$code $([ "$SECONDS" -lt 7 ] && echo soon) $(renewed)" "0 soon 1 1 1"
    kill "$many"
    kill "$other"
    # A cp that takes its time.
    mkdir ~/bin; printf '#!/bin/sh\nsleep 60\n' > ~/bin/cp; chmod +x ~/bin/cp; echo a > ~/film
    hyprctl eval "hl.env('PATH', '$HOME/bin:$PATH')" > /dev/null
    shells -TERM > /dev/null; sleep 0.5; mgem reload
    bash /usr/share/mgem/qml/Mgem/Files/clipboard.sh copy "file://$HOME/film" > /dev/null 2>&1 & sleep 0.5
    point 700 500; click; type -M ctrl -k v -m ctrl; sleep 1.5
    check "a copy is on its way" "$(ls -A ~/Desktop | cut -c1-10)" .mgem-part
    refused "not while the desktop copies" "Something is still being done from the desktop. Reload MGEM when that is done."
    shells -STOP > /dev/null
    refused "nor when it hangs then" 'The desktop does not answer and is still copying files. "mgem reload --now" breaks that off.'
    old="$(shells)"
    mgem reload --now; check "but when it is told to" "$? $(renewed)" "0 1 1 1"
    check "and nothing is left of the copy" "$(grep -lx cp /proc/[0-9]*/comm 2> /dev/null)$(ls -A ~/Desktop)" ""
}

stuck() {
    mkdir /tmp/hangs
    cat > /tmp/hangs/quickshell <<'SH'
#!/bin/sh
case "$*" in *leave) kill -STOP "$SHELL_THERE"; echo ok ;; *) exec /usr/bin/quickshell "$@" ;; esac
SH
    chmod +x /tmp/hangs/quickshell
    old="$(shells)"
    SHELL_THERE="$old" PATH="/tmp/hangs:$PATH" mgem reload
    check "one that hangs as it ends is replaced" "$? $(renewed)" "0 1 1 1"
    old="$(shells -STOP)"
    kill() { [ "$1" = -KILL ] || builtin kill "$@"; }
    export -f kill
    check "one that cannot be ended is told of" "$(mgem reload 2>&1)" "mgem: The old menu bar cannot be ended"
    check "and there is no second one, but the lock" "$([ "$(shells)" = "$old" ] && echo same) $(scripts) $(hyprctl -j locked | jq -r .locked)" "same 1 true"
}

case "${1:-}" in
    menu | broken | password | waits | copies | stuck | hangs) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
