#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session what happens when nobody uses the computer: "power.sh idle"
# the times, "power.sh keys" the power button and the lid, "power.sh lock" when the screen is locked,
# "power.sh awake" the switch to stay awake, "power.sh asleep" that it is locked before the computer
# sleeps by itself. A minute lasts a second here, and systemctl, busctl, gdbus and systemd-inhibit are stand-ins: nothing goes to sleep. Runs
# inside a session on a screen of 1280 x 720 at scale 1, started by "dev session".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This is about sleep, so it runs only in the container." >&2; exit 2; }
export POWER=/tmp/power
mkdir -p "$POWER/bin"
: > "$POWER/calls"
: > "$POWER/login"

cat > "$POWER/bin/systemctl" <<'SH'
#!/bin/sh
case "$*" in *suspend*) echo "$@" >> "$POWER/calls" ;; esac
SH
cat > "$POWER/bin/busctl" <<'SH'
#!/bin/sh
case "$*" in *BlockInhibited*) echo "s \"$(cat "$POWER/blocked" 2> /dev/null)\"" ;; *) exit 1 ;; esac
SH
cat > "$POWER/bin/gdbus" <<'SH'
#!/bin/sh
case "$*" in *login1*) exec tail ---disable-inotify -s 0.1 -n 0 -f "$POWER/login" ;; *) exec /usr/bin/gdbus "$@" ;; esac
SH
cat > "$POWER/bin/systemd-inhibit" <<'SH'
#!/bin/sh
held="$POWER/held-${1#--what=}"
echo "$$" > "$held"
trap 'rm -f "$held"; exit' TERM
exec 3<&0
cat <&3 > /dev/null &
wait
rm -f "$held"
SH
chmod +x "$POWER"/bin/*

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
set_to() { echo "$1" > ~/.config/mgem/settings.json; sleep 0.4; }
lit() { hyprctl -j monitors | jq -r '.[0].dpmsStatus'; }
dim() { hyprctl -j layers | jq '[.. | objects | select(.namespace? == "mgem-dim")] | length'; }
screen() { echo "$(lit) $(dim)"; }
sleeps() { grep -c suspend "$POWER/calls"; }
# Waits up to five seconds for what a command prints to become this.
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 50); do found="$("$3")"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
held() { (cd "$POWER" && ls -d held-* 2> /dev/null | sed 's/held-//' | xargs); }
shell() {
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' < "$process/cmdline" 2>/dev/null | grep -q 'apps/shell.qml'; then kill "$1" "${process#/proc/}"; fi
    done
    sleep 0.5
}

shell -TERM
set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0, "sleepLocks": false }'
hyprctl eval "hl.exec_cmd('env XDG_SESSION_ID=22 PATH=$POWER/bin:$PATH POWER=$POWER MGEM_MINUTE=1 mgem-shell > /tmp/shell.log 2>&1')" > /dev/null
sleep 2

if [ "$1" = keys ]; then
    hyprctl eval 'hl.config({ input = { resolve_binds_by_sym = true } })' > /dev/null
    check "at first the button and the lid are the system's" "$(held)" ""
    type -k XF86PowerOff; sleep 0.5
    check "and the button does nothing here" "$(sleeps)" 0
    set_to '{ "mainsDim": 0, "mainsOff": 0, "powerKey": "sleep", "lid": "none", "lockAfter": 0, "sleepLocks": false }'
    soon "both are taken" "handle-lid-switch handle-power-key" held
    type -k XF86PowerOff; sleep 0.5
    check "the button sends it to sleep" "$(sleeps)" 1
    echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)" >> "$POWER/login"
    sleep 0.3
    type -k XF86PowerOff; sleep 0.5
    check "the press that wakes it does not" "$(sleeps)" 1
    set_to '{ "mainsDim": 0, "mainsOff": 0, "powerKey": "none", "lockAfter": 0, "sleepLocks": false }'
    soon "the lid is given back" "handle-power-key" held
    sleep 3
    type -k XF86PowerOff; sleep 0.5
    check "the button does nothing" "$(sleeps)" 1
    shell -KILL
    soon "nothing is held after the shell" "" held
    exit "$failed"
fi

if [ "$1" = awake ]; then
    point 640 360
    choose() { point 30 14; click; type -k Up -k Up -k Up -k Return; }
    choose
    set_to '{ "mainsDim": 1, "mainsOff": 2, "mainsSleep": 3, "lockAfter": 2, "sleepLocks": false }'
    sleep 5
    grim /mgem/.project/tools/check/tmp-awake.png 2> /dev/null
    check "kept awake, nothing happens by itself" "$(screen) $(sleeps) $(hyprctl -j locked | jq -r .locked)" "true 0 0 false"
    set_to '{ "mainsDim": 1, "mainsOff": 0, "lockAfter": 0, "sleepLocks": false }'
    sleep 2
    check "nor with other times" "$(screen)" "true 0"
    choose
    point 640 360
    soon "switched off, the times count again" "true 1" screen
    exit "$failed"
fi

is_locked() { hyprctl -j locked | jq -r .locked; }
unlock() { type "open sesame" -k Return; sleep 1.5; }
if [ "$1" = asleep ]; then
    : > "$POWER/calls"
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0, "mainsSleep": 2 }'
    asleep() { sleeps | sed 's/^[1-9][0-9]*$/yes/'; }
    soon "it goes to sleep by itself" yes asleep
    check "and is locked by then" "$(is_locked)" true
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0 }'
    unlock
    printf '#!/bin/sh\nexit 1\n' > "$POWER/bin/mgem-lock"; chmod +x "$POWER/bin/mgem-lock"
    : > "$POWER/calls"
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0, "mainsSleep": 2 }'
    told() { hyprctl -j clients | jq -r '.[].title' | grep -x "Not locked"; }
    soon "a lock that fails is told of" "Not locked" told
    check "and there is no sleep without it" "$(sleeps)" 0
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0 }'
    rm "$POWER/bin/mgem-lock"
    type -k Return; sleep 0.3
    login() { echo "/org/freedesktop/login1$1" >> "$POWER/login"; }
    login ": org.freedesktop.login1.Manager.PrepareForSleep (true,)"; sleep 1.5
    unlock
    soon "opened on the way to sleep, it is locked again" true is_locked
    login ": org.freedesktop.login1.Manager.PrepareForSleep (false,)"; sleep 1.5
    check "and is so after it" "$(is_locked)" true
    unlock
    exit "$failed"
fi

if [ "$1" = lock ]; then
    login() { echo "/org/freedesktop/login1$1" >> "$POWER/login"; }
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0 }'
    soon "sleep is held up from the start" sleep held
    login ": org.freedesktop.login1.Manager.PrepareForSleep (true,)"
    for _ in $(seq 40); do [ -z "$(held)" ] && break; sleep 0.1; done
    check "it goes on once the screen is locked" "$(held) $(is_locked) $([ -e "$XDG_RUNTIME_DIR/mgem-locked" ] && echo sign)" " true sign"
    login ": org.freedesktop.login1.Manager.PrepareForSleep (false,)"; sleep 0.5
    unlock
    shell -KILL; sleep 2.5
    soon "the next sleep is held up again, also after a crash of the shell" sleep held
    login "/session/_322: org.freedesktop.login1.Session.Lock ()"; sleep 1.5
    unlock
    check "the password opens it" "$(is_locked)" false
    login "/session/_31: org.freedesktop.login1.Session.Lock ()"; sleep 1.5
    check "another session's lock is not ours" "$(is_locked)" false
    login "/session/_322: org.freedesktop.login1.Session.Lock ()"; sleep 1.5
    check "loginctl lock-session locks" "$(is_locked)" true
    unlock
    point 640 360
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 3, "sleepLocks": false }'
    soon "sleep is not held up when it does not lock" "" held
    sleep 4
    check "it locks when nobody uses it" "$(is_locked)" true
    unlock
    check "and opens" "$(is_locked)" false
    exit "$failed"
fi

sleep 1
check "with no times nothing happens" "$(lit) $(dim) $(sleeps)" "true 0 0"
point 640 360
set_to '{ "mainsDim": 2, "mainsOff": 5, "lockAfter": 0, "sleepLocks": false }'
soon "the screen gets dark" "true 1" screen
soon "then it goes off, all black" "false 1" screen
point 600 300; sleep 0.3
check "the pointer brings it back" "$(lit) $(dim)" "true 0"
soon "it gets dark again" 1 dim
type a; sleep 0.2
check "a key ends that too" "$(dim)" 0

echo "sleep:idle" > "$POWER/blocked"
set_to '{ "mainsDim": 0, "mainsOff": 2, "mainsSleep": 3, "lockAfter": 0, "sleepLocks": false }'
sleep 4
check "what forbids being idle keeps it awake" "$(lit) $(sleeps)" "false 0"
rm "$POWER/blocked"; sleep 1.5
check "after that it sleeps" "$([ "$(sleeps)" -gt 0 ] && echo yes)" yes
check "and asks what else forbids it" "$(tail -n 1 "$POWER/calls" | grep -c -- --check-inhibitors=yes)" 1
echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)" >> "$POWER/login"
sleep 0.5
check "waking lights the screen" "$(lit)" true
soon "and the times begin again" false lit
shell -KILL
point 640 360; sleep 0.3
check "the screen comes back without the shell" "$(lit)" true
exit "$failed"
