#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session what happens when nobody uses the computer: "power.sh idle"
# the times, "power.sh keys" the power button and the lid, "power.sh lock" when the screen is locked,
# "power.sh back" that nobody who is back before the lock sees the session, "power.sh unlocked" the same when it fails,
# "power.sh through" that nothing gets through the black, "power.sh underway" what else can happen before the lock,
# "power.sh anew" a mgem-shell that starts again then, "power.sh broken" a lock that cannot even be started,
# "power.sh battery" that the times for the battery hold without the plug, "power.sh awake" the switch to stay awake, "power.sh reload" that nothing is missed while mgem-shell
# starts again, "power.sh lost" the same when it does not, "power.sh asleep" that it is locked before the computer sleeps by itself. A minute lasts
# a second here, and systemctl, busctl, gdbus and systemd-inhibit are stand-ins: nothing goes to sleep. Runs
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
case "$*" in *login1*) [ ! -e "$POWER/late" ] || sleep 2; echo "The name org.freedesktop.login1 is owned by :1.1"; exec tail ---disable-inotify -s 0.1 -n 0 -f "$POWER/login" ;; *) exec /usr/bin/gdbus "$@" ;; esac
SH
cat > "$POWER/bin/systemd-inhibit" <<'SH'
#!/bin/sh
held="$POWER/held-${1#--what=}"
while [ "${1#--}" != "$1" ]; do shift; done
[ ! -e "$POWER/late" ] || sleep 2
echo "$$" > "$held"
trap 'rm -f "$held"; kill $!; exit' TERM
exec 3<&0
"$@" <&3 &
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
held() { # what is held, by those that still run: one that was killed leaves its file
    local file
    for file in "$POWER"/held-*; do kill -0 "$(cat "$file")" && echo "${file##*/held-}"; done 2> /dev/null | xargs
}
shell() {
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' < "$process/cmdline" 2>/dev/null | grep -q 'apps/shell.qml'; then kill "$1" "${process#/proc/}"; fi
    done
    sleep 0.5
}

[ "$1" != through ] || export MGEM_APPLETS=/mgem/tests/applets
start() {
    hyprctl eval "hl.exec_cmd('env XDG_SESSION_ID=22 PATH=$POWER/bin:$PATH POWER=$POWER MGEM_APPLETS=${MGEM_APPLETS:-} MGEM_MINUTE=1 mgem-shell > /tmp/shell.log 2>&1')" > /dev/null
}
shell -TERM
set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0, "sleepLocks": false }'
start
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

if [ "$1" = battery ]; then
    # busctl is a stand-in only in the PATH of the shell.
    . /mgem/tests/made_up_upower.sh
    shell -TERM
    upower_start
    set_to '{ "mainsDim": 0, "mainsOff": 0, "batteryDim": 2, "batteryOff": 0, "lockAfter": 0, "sleepLocks": false }'
    hyprctl eval "hl.exec_cmd('env DBUS_SYSTEM_BUS_ADDRESS=$upower_bus PATH=$POWER/bin:$PATH POWER=$POWER MGEM_MINUTE=1 mgem-shell')" > /dev/null
    sleep 5
    check "with the plug in the times for mains hold" "$(screen)" "true 0"
    plugged false
    soon "without it those for the battery do" "true 1" screen
    plugged true; point 640 360
    sleep 4
    check "and with it those for mains again" "$(screen)" "true 0"
    upower_end
    exit "$failed"
fi

if [ "$1" = awake ]; then
    point 640 360
    choose() { point 30 14; click; type -k Up -k Up -k Up -k Up -k Return; }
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
case "$1" in back | unlocked | through | underway | anew | broken)
    # A lock that takes its time, or fails while there is this file.
    cat > "$POWER/bin/mgem-lock" <<'SH'
#!/bin/sh
sleep "$(cat "$POWER/slow" 2> /dev/null || echo 1.5)"
[ ! -e "$POWER/fails" ] || exit 1
exec /mgem/bin/mgem-lock "$@"
SH
    # A window that notes what is typed.
    cat > "$POWER/bin/notes" <<'SH'
#!/bin/sh
# It is told of clicks too.
printf '\033[?1000h\033[?1006h'
while read -r line; do echo "$line" >> "$POWER/typed"; done
SH
    chmod +x "$POWER"/bin/*
    typed() { cat "$POWER/typed" 2> /dev/null | xargs; }
    # Whether the screen is black, below Hyprland's own notes at the top, and whether it is locked.
    seen() { echo "$([ "$(grim -g "0,100 1280x620" -t ppm - | tail -c +17 | tr -d '\0' | wc -c)" = 0 ] && echo black || echo lit) $(is_locked)"; }
    back() { point $((600 + RANDOM % 80)) 300; }
    login() { echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep ($1,)" >> "$POWER/login"; }
    now() { echo "$(dim) $(is_locked)"; }
    # Nobody uses the computer until it is black, once.
    leave() {
        set_to "{ \"mainsDim\": 0, \"mainsOff\": 0, \"lockAfter\": 1, \"sleepLocks\": false ${1:-} }"
        soon "without use it is black" 1 dim
        set_to "{ \"mainsDim\": 0, \"mainsOff\": 0, \"lockAfter\": 0, \"sleepLocks\": false ${1:-} }"
    }
    ;;
esac
if [ "$1" = back ]; then
    # Long enough for what is typed before it.
    echo 3 > "$POWER/slow"
    hyprctl eval "hl.exec_cmd('env POWER=$POWER kitty $POWER/bin/notes')" > /dev/null
    sleep 2
    type one -k Return
    soon "the window takes what is typed" one typed
    click; type -k Return
    check "and clicks" "$([ "$(typed)" != one ] && echo yes)" yes
    echo one > "$POWER/typed"
    set_to '{ "mainsDim": 0, "mainsOff": 1, "lockAfter": 1, "sleepLocks": false }'
    soon "without use it gets black" 1 dim
    back
    check "who is back before the lock sees nothing but black" "$(seen)" "black false"
    click
    type two -k Return
    soon "then it is locked" true is_locked
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0 }'
    # A lock that was asked for while it is locked has to be over.
    sleep 3
    unlock
    check "the password opens it" "$(is_locked)" false
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 1, "sleepLocks": false }'
    soon "it is black also when the screens stay on" 1 dim
    back
    check "until it is locked" "$(seen)" "black false"
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0 }'
    soon "which comes again" true is_locked
    soon "and takes the black away" 0 dim
    unlock
    type three -k Return
    soon "what was typed in the dark went nowhere" "one three" typed
    exit "$failed"
fi
if [ "$1" = unlocked ]; then
    touch "$POWER/fails"
    set_to '{ "mainsDim": 0, "mainsOff": 0, "lockAfter": 0 }'
    login true
    soon "on the way to sleep it is black" 1 dim
    sleep 2; login false; sleep 2.5; back
    check "and stays so when the lock fails" "$(dim) $(is_locked)" "1 false"
    grim /mgem/dist/power-unlocked.png
    soon "with a few words on it" "lit false" seen
    rm "$POWER/fails"
    soon "it is tried again until it holds" true is_locked
    soon "and the black is gone" 0 dim
    unlock
    check "then the password opens it" "$(is_locked)" false
    exit "$failed"
fi

bars() { hyprctl -j layers | grep -c '"namespace": "mgem-bar"'; }
if [ "$1" = through ]; then
    hyprctl eval 'hl.config({ input = { resolve_binds_by_sym = true } })' > /dev/null
    printf '#!/bin/bash\ntrap "stty size >> $POWER/sizes" WINCH\nwhile :; do sleep 0.05; done\n' > "$POWER/bin/sizes"; chmod +x "$POWER/bin/sizes"
    super() { type -M logo -k "$1" -m logo; sleep 0.7; }
    layers() { hyprctl -j layers | grep -c "\"namespace\": \"$1\""; }
    windows() { hyprctl -j clients | jq -c '[.[] | select(.class == "kitty") | .size]'; }
    red() { grim -g "350,150 1x1" -t ppm - | tail -c 3 | od -An -tu1 | xargs; }
    mgem mode strip
    hyprctl eval "hl.exec_cmd('env POWER=$POWER kitty $POWER/bin/sizes')" > /dev/null; sleep 1.5
    before="$(windows)"
    touch "$POWER/fails"
    read -r x _ < <(/mgem/tests/applets/where.sh 600 680)
    point "$x" 14; click middle
    check "the panel of an applet is open" "$(red)" "255 0 0"
    leave ', "powerKey": "sleep"'
    back
    check "it is not over the black" "$(seen)" "black false"
    super space
    check "the launcher does not open there by its key" "$(layers mgem-launcher)" 0
    mgem launch > /dev/null; sleep 0.3
    check "nor when it is asked for" "$(layers mgem-launcher)" 0
    super Return; super q
    check "no program starts or ends, and the windows are as they were" "$(windows)" "$before"
    super Escape
    check "nor is it locked by the key, as MGEM does that itself" "$(now)" "1 false"
    type -k XF86PowerOff; sleep 0.5
    check "the power button works" "$(sleeps)" 1
    rm "$POWER/fails"
    soon "it is locked" true is_locked
    soon "and the bar is there again" 1 bars
    changes() { cat "$POWER/sizes" 2> /dev/null | wc -l; }
    check "no window has changed its size, not even for a moment" "$(changes)" 0
    unlock
    super space
    check "then the keys work" "$(layers mgem-launcher)" 1
    type -k Escape; mgem titles; sleep 0.5
    check "and a change of its size would have been seen" "$([ "$(changes)" -gt 0 ] && echo yes)" yes
    exit "$failed"
fi
if [ "$1" = underway ]; then
    echo 3 > "$POWER/slow"
    leave
    login true; sleep 0.4
    check "a sleep that does not lock leaves the black" "$(now)" "1 false"
    login false; sleep 0.4
    check "and so does its end" "$(now)" "1 false"
    soon "until it is locked" "0 true" now
    unlock
    touch "$POWER/fails"
    leave
    /mgem/bin/mgem-lock wait
    unlock
    check "an unlock ends the black of a lock that fails" "$(now)" "0 false"
    sleep 4
    check "and nothing locks again" "$(now)" "0 false"
    exit "$failed"
fi
if [ "$1" = anew ]; then
    # Nothing starts this shell again.
    gone() { kill -KILL $(grep -lx mgem-shell /proc/[0-9]*/comm | cut -d/ -f3); shell -KILL; }
    export XDG_CURRENT_DESKTOP=MGEM:Hyprland
    touch "$POWER/fails"
    leave
    check "it does not reload while it is black" "$(quickshell ipc --path /usr/share/mgem/apps/shell.qml call shell leave | grep -c 'being locked')" 1
    shell -KILL; sleep 0.5
    soon "after a crash it is black again" "1 false" now
    rm "$POWER/fails"
    soon "and is locked" "0 true" now
    unlock; sleep 2
    check "once" "$(now)" "0 false"

    touch "$POWER/fails"
    leave
    /mgem/bin/mgem-lock wait
    rm "$POWER/fails"
    gone
    unlock
    start; sleep 5
    check "a shell that comes after the unlock does not lock again" "$(now) $(bars)" "0 false 1"
    exit "$failed"
fi
if [ "$1" = broken ]; then
    cp "$POWER/bin/mgem-lock" "$POWER/right"
    printf '#!/nowhere\n' > "$POWER/bin/mgem-lock"
    leave
    soon "a lock that cannot be started is told of" "lit false" seen
    cp "$POWER/right" "$POWER/bin/mgem-lock"
    soon "and is tried again" "0 true" now
    unlock
    check "the password opens it" "$(now)" "0 false"
    shell -TERM
    touch "$POWER/fails"
    start; sleep 2
    leave
    shell -TERM
    check "a shell that is stopped shows the session" "$(now) $([ -e "$XDG_RUNTIME_DIR/mgem-hiding" ] && echo left)" "0 false "
    exit "$failed"
fi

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

if [ "$1" = reload ] || [ "$1" = lost ]; then
    export XDG_CURRENT_DESKTOP=MGEM:Hyprland PATH="$POWER/bin:$PATH"
    hyprctl eval "hl.env('PATH', '$PATH'); hl.env('POWER', '$POWER'); hl.env('XDG_SESSION_ID', '22')" > /dev/null
    set_to '{ "mainsDim": 0, "mainsOff": 0, "powerKey": "none", "lockAfter": 0 }'
    soon "sleep is held up, and the button taken" "handle-power-key sleep" held
fi
if [ "$1" = lost ]; then
    # A Quickshell that cannot show the bar while there is this file, and what is told without the shell.
    cat > "$POWER/bin/quickshell" <<'SH'
#!/bin/bash
[ "$*" != "--path /usr/share/mgem/apps/shell.qml" ] || [ ! -e "$POWER/fails" ] || exit 1
exec -a quickshell /usr/bin/quickshell "$@"
SH
    printf '#!/bin/sh\necho "$*" >> "$POWER/journal"\n' > "$POWER/bin/logger"
    printf '#!/bin/sh\n[ "$1" != notify ] || echo "$*" >> "$POWER/notes"\nPATH="${PATH#*:}" exec hyprctl "$@"\n' > "$POWER/bin/hyprctl"
    chmod +x "$POWER"/bin/*
    hash -r
    scripts() { grep -lx "$1" /proc/[0-9]*/comm 2> /dev/null | cut -d/ -f3; }

    mgem reload > /dev/null 2>&1 &
    while [ "$(bars)" != 0 ]; do :; done
    # shellcheck disable=SC2046
    kill -KILL $(scripts mgem-reload); wait $! 2> /dev/null
    soon "the bar comes back when the script is killed" 1 bars
    soon "and what keeps the computer from sleeping" "handle-power-key sleep" held

    touch "$POWER/fails"; rm -f "$POWER/journal"
    mgem reload > /dev/null 2>&1 & reloading=$!
    while [ "$(bars)" != 0 ]; do sleep 0.1; done
    echo "/org/freedesktop/login1/session/_322: org.freedesktop.login1.Session.Lock ()" >> "$POWER/login"
    sleep 2
    check "a lock that is asked for while no shell comes does not wait" "$(is_locked) $(kill -0 "$reloading" && echo waits)" "true waits"
    unlock
    wait "$reloading"; code=$?
    check "without a new shell the screen is locked" "$code $(is_locked)" "1 true"
    check "the journal and Hyprland tell of it" \
        "$(grep -c 'mgem-reload.*has not come back' "$POWER/journal") $(grep -c 'has not come back' "$POWER/notes")" "1 1"
    rm "$POWER/fails"
    unlock
    soon "and the bar can still come" 1 bars
    exit "$failed"
fi

if [ "$1" = reload ]; then
    # Notes each moment in which nothing holds up the sleep, and calls for the lock while there is no shell.
    watch() {
        local asked=no now
        while [ ! -e "$POWER/enough" ]; do
            now="$(held)"
            [[ $now = *sleep* ]] || echo sleep >> "$POWER/gaps"
            [[ $now = *power-key* ]] || echo button >> "$POWER/gaps"
            if [ "$asked" = no ] && ! hyprctl -j layers | grep -q mgem-bar; then
                echo "/org/freedesktop/login1/session/_322: org.freedesktop.login1.Session.Lock ()" >> "$POWER/login"
                asked=yes
                echo asked > "$POWER/asked"
            fi
        done
    }
    watch & watching=$!
    mgem reload; code=$?
    touch "$POWER/enough"; wait "$watching"
    check "it reloads" "$code $(cat "$POWER/asked")" "0 asked"
    check "sleep and the button were held at every moment" "$(sort "$POWER/gaps" 2> /dev/null | uniq -c)" ""
    soon "only the new shell holds them then" "handle-power-key sleep" held
    soon "a lock that was asked for meanwhile comes" true is_locked
    unlock
    check "and opens" "$(is_locked)" false

    # logind takes longer than a reload waits for it.
    touch "$POWER/late"
    mgem reload 2> /dev/null & sleep 2.5; kill -TERM $!; wait $!; sleep 0.3
    check "told to stop, it lets go at once" "$(held)" "handle-power-key sleep"
    rm "$POWER/enough" "$POWER/asked"
    watch & watching=$!
    mgem reload
    touch "$POWER/enough"; wait "$watching"
    check "nor is there a gap when logind is slow to answer" "$(sort "$POWER/gaps" 2> /dev/null | uniq -c)" ""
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
