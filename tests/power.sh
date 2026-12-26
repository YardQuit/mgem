#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session what happens when nobody uses the computer: "power.sh idle"
# the times, "power.sh keys" the power button and the lid. A minute lasts a second here, and
# systemctl, busctl, gdbus and systemd-inhibit are stand-ins: nothing goes to sleep. Runs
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
sleeps() { grep -c suspend "$POWER/calls"; }
held() { (cd "$POWER" && ls -d held-* 2> /dev/null | sed 's/held-//' | xargs); }
shell() {
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' < "$process/cmdline" 2>/dev/null | grep -q 'apps/shell.qml'; then kill "$1" "${process#/proc/}"; fi
    done
    sleep 0.5
}

shell -TERM
set_to '{ "mainsDim": 0, "mainsOff": 0 }'
hyprctl eval "hl.exec_cmd('env PATH=$POWER/bin:$PATH POWER=$POWER MGEM_MINUTE=1 mgem-shell > /tmp/shell.log 2>&1')" > /dev/null
sleep 2

if [ "$1" = keys ]; then
    hyprctl eval 'hl.config({ input = { resolve_binds_by_sym = true } })' > /dev/null
    check "at first the button and the lid are the system's" "$(held)" ""
    type -k XF86PowerOff; sleep 0.5
    check "and the button does nothing here" "$(sleeps)" 0
    set_to '{ "mainsDim": 0, "mainsOff": 0, "powerKey": "sleep", "lid": "none" }'
    check "both are taken" "$(held)" "handle-lid-switch handle-power-key"
    type -k XF86PowerOff; sleep 0.5
    check "the button sends it to sleep" "$(sleeps)" 1
    echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)" >> "$POWER/login"
    sleep 0.3
    type -k XF86PowerOff; sleep 0.5
    check "the press that wakes it does not" "$(sleeps)" 1
    set_to '{ "mainsDim": 0, "mainsOff": 0, "powerKey": "none" }'
    check "the lid is given back" "$(held)" "handle-power-key"
    sleep 3
    type -k XF86PowerOff; sleep 0.5
    check "the button does nothing" "$(sleeps)" 1
    shell -KILL
    check "nothing is held after the shell" "$(held)" ""
    exit "$failed"
fi

sleep 1
check "with no times nothing happens" "$(lit) $(dim) $(sleeps)" "true 0 0"
point 640 360
set_to '{ "mainsDim": 2, "mainsOff": 5 }'
sleep 2.5
check "the screen gets dark" "$(lit) $(dim)" "true 1"
sleep 2.5
check "then it goes off" "$(lit) $(dim)" "false 0"
point 600 300; sleep 0.3
check "the pointer brings it back" "$(lit) $(dim)" "true 0"
sleep 2.2
check "it gets dark again" "$(dim)" 1
type a; sleep 0.2
check "a key ends that too" "$(dim)" 0

echo "sleep:idle" > "$POWER/blocked"
set_to '{ "mainsDim": 0, "mainsOff": 2, "mainsSleep": 3 }'
sleep 4
check "what forbids being idle keeps it awake" "$(lit) $(sleeps)" "false 0"
rm "$POWER/blocked"; sleep 1.5
check "after that it sleeps" "$([ "$(sleeps)" -gt 0 ] && echo yes)" yes
check "and asks what else forbids it" "$(tail -n 1 "$POWER/calls" | grep -c -- --check-inhibitors=yes)" 1
echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)" >> "$POWER/login"
sleep 0.5
check "waking lights the screen" "$(lit)" true
sleep 2.3
check "and the times begin again" "$(lit)" false
shell -KILL
point 640 360; sleep 0.3
check "the screen comes back without the shell" "$(lit)" true
exit "$failed"
