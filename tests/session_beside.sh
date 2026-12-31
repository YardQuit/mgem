#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks with a real systemd and logind that MGEM leaves another desktop of the same person alone when it starts, ends and
# is cut off, and that the desktop portals end with MGEM when there is no other. Hyprland, the portals and the other
# desktop are stand-ins. Runs only in a container that is thrown away: "dev network /mgem/tests/session_beside.sh".
set -uo pipefail
OWN=/usr/lib64/mgem/hyprland/bin
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ "$(id -u)" = 0 ] || { echo "This runs only as the root of a container." >&2; exit 2; }
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
id="$(id -u dev)"
user() { runuser -u dev -- env XDG_RUNTIME_DIR="/run/user/$id" systemctl --user "$@"; }
# Prints which of the units run.
running() { for unit in "$@"; do [ "$(user is-active "$unit")" != active ] || printf '%s ' "${unit%%.*}"; done; }
# Waits until just these of the units run, and prints which do.
become() { # what is waited for, then units
    local wanted="$1"; shift
    for _ in $(seq 50); do [ "$(running "$@")" = "$wanted" ] && break; sleep 0.1; done
    sleep 0.3; running "$@"
}

units=/etc/systemd/user
mkdir -p "$OWN" "$units"
cp /mgem/session/mgem-session.target "$units/"
unit() { printf '%s\n' "${@:2}" '[Service]' 'ExecStart=/usr/bin/sleep infinity' > "$units/$1.service"; }
# As the packages of the portals have them.
unit xdg-desktop-portal '[Unit]' PartOf=graphical-session.target Requisite=graphical-session.target After=graphical-session.target
unit xdg-desktop-portal-gtk '[Unit]' PartOf=graphical-session.target After=graphical-session.target
unit mgem-portal '[Unit]' PartOf=graphical-session.target After=graphical-session.target
unit other-shell '[Unit]' PartOf=graphical-session.target
# As pam-kwallet has it: hands the waiting password store what PAM left in the environment of the login.
printf '%s\n' '[Unit]' PartOf=graphical-session.target '[Service]' Type=oneshot \
    'ExecStart=/usr/bin/sh -c "echo $${PAM_KWALLET5_LOGIN:-nothing} > /tmp/wallet"' > "$units/plasma-kwallet-pam.service"
printf '%s\n' '[Unit]' BindsTo=graphical-session.target Wants=other-shell.service > "$units/other.target"
cat > "$OWN/start-hyprland" <<'EOF'
#!/usr/bin/sh
systemctl --user start mgem-session.target
systemctl --user start xdg-desktop-portal xdg-desktop-portal-gtk mgem-portal
touch /tmp/runs
while [ -e /tmp/runs ]; do sleep 0.1; done
EOF
[ -e /usr/bin/gsettings ] || printf '#!/usr/bin/sh\n' > /usr/bin/gsettings
chmod +x "$OWN/start-hyprland" /usr/bin/gsettings
systemctl start systemd-logind "user@$id"
user daemon-reload
# A login with a screen, as a login screen makes it.
login() { # name, command
    systemd-run --quiet --collect --unit="$1" --uid=dev --property=PAMName=login --property=KillMode=mixed \
        --setenv=XDG_SESSION_TYPE=wayland --setenv=HOME=/home/dev "${@:2}"
}
start() {
    rm -f /tmp/runs
    login mgem --setenv=PAM_KWALLET5_LOGIN=/made/up.socket /mgem/bin/mgem-session
    for _ in $(seq 100); do [ -e /tmp/runs ] && return; sleep 0.1; done
    echo "FAIL the session does not start"; journalctl -u mgem --no-pager | tail; exit 1
}
over() { for _ in $(seq 50); do systemctl -q is-active mgem || break; sleep 0.1; done; }
stop() { rm -f /tmp/runs; over; }
cut_off() { systemctl kill --signal=KILL mgem; over; }

portals=(xdg-desktop-portal.service xdg-desktop-portal-gtk.service mgem-portal.service)
mine=(mgem-session.target "${portals[@]}" graphical-session.target)
all="mgem-session xdg-desktop-portal xdg-desktop-portal-gtk mgem-portal graphical-session "
start
check "alone: the portals run" "$(become "$all" "${mine[@]}")" "$all"
for _ in $(seq 50); do [ -s /tmp/wallet ] && break; sleep 0.1; done
check "alone: the password store gets what PAM left for it" "$(cat /tmp/wallet 2>&1)" /made/up.socket
stop
check "alone: all of it ends with the session" "$(become "" "${mine[@]}")" ""
check "and systemd keeps nothing of what PAM left" "$(user show-environment | grep PAM_KWALLET)" ""
start
cut_off
shell="$(user show -P MainPID mgem-portal.service)"
start
check "alone: after one that was cut off the portals are new" "$([ "$(user show -P MainPID mgem-portal.service)" != "$shell" ] && running "${mine[@]}")" "$all"
stop
become "" "${mine[@]}" > /dev/null

login other /usr/bin/sleep infinity
user start other.target
sleep 0.5
theirs=(other.target other-shell.service graphical-session.target)
their_pid="$(user show -P MainPID other-shell.service)"
same() { echo "$(running "${theirs[@]}")$([ "$(user show -P MainPID other-shell.service)" = "$their_pid" ] && echo same)"; }
good="other other-shell graphical-session same"
start
check "another desktop goes on when MGEM starts" "$(same)" "$good"
stop
sleep 1
check "and when it ends" "$(same)" "$good"
check "and MGEM's own part has ended" "$(running mgem-session.target mgem-portal.service)" ""
start
cut_off
sleep 1
check "and when MGEM is cut off" "$(same)" "$good"
start
check "and when it starts after that" "$(same)" "$good"
stop
pid="$(systemctl show -P MainPID other)"
rm -f /tmp/runs
runuser -u dev -- env HOME=/home/dev XDG_RUNTIME_DIR="/run/user/$id" WAYLAND_DISPLAY=wayland-0 \
    XDG_SESSION_ID="$(sed 's/.*session-\(.*\)\.scope.*/\1/' "/proc/$pid/cgroup")" /mgem/bin/mgem-session > /dev/null 2>&1 & window=$!
for _ in $(seq 100); do [ -e /tmp/runs ] && break; sleep 0.1; done
rm -f /tmp/runs; wait "$window"; sleep 1
check "and when MGEM was a window in it" "$(same)" "$good"
start
systemctl stop other
user stop other.target
stop
check "all of it ends when the other has gone first" "$(become "" "${mine[@]}")" ""
exit "$failed"
