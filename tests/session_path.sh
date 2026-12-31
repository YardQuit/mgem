#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks with a real systemd what bin/mgem-session does to the PATH that it gives programs: MGEM's folder is in
# front while the session runs, what environment.d or another desktop has set stays, and nothing of MGEM's is left.
# Hyprland is a stand-in. Runs only in a container that is thrown away: "dev network /mgem/tests/session_path.sh".
set -uo pipefail
OWN=/usr/lib64/mgem/hyprland/bin
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ "$(id -u)" = 0 ] || { echo "This runs only as the root of a container." >&2; exit 2; }
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
id="$(id -u dev)"
as_dev() { runuser -u dev -- env HOME=/home/dev XDG_RUNTIME_DIR="/run/user/$id" "$@"; }
path() { as_dev systemctl --user show-environment | sed -n 's/^PATH=//p'; }
# What a program sees that systemd starts.
seen() { as_dev systemd-run --user --quiet --pipe --wait sh -c 'echo "$PATH $(command -v hyprctl)"'; }

mkdir -p "$OWN"
printf '#!/usr/bin/sh\n' > "$OWN/hyprctl"
# Hyprland gives systemd the PATH it has, unless told not to, when it starts and again when it ends.
printf '#!/usr/bin/sh\ngive() { [ -n "$HYPRLAND_NO_SD_VARS" ] || systemctl --user import-environment PATH; }\ngive\ntouch /tmp/runs\nwhile [ -e /tmp/runs ]; do sleep 0.1; done\ngive\n' > "$OWN/start-hyprland"
[ -e /usr/bin/gsettings ] || printf '#!/usr/bin/sh\n' > /usr/bin/gsettings
chmod +x "$OWN"/* /usr/bin/gsettings
as_dev mkdir -p /home/dev/.config/environment.d
start() { # the PATH of the login, and other variables of it
    rm -f /tmp/runs
    as_dev env PATH="$1" "${@:2}" /mgem/bin/mgem-session > /tmp/log 2>&1 & session=$!
    for _ in $(seq 100); do [ -e /tmp/runs ] && return; sleep 0.1; done
    echo "FAIL the session does not start: $(cat /tmp/log)"; exit 1
}
stop() { rm -f /tmp/runs; wait "$session"; }
kill_session() { pkill -KILL -x mgem-session; wait "$session" 2> /dev/null; rm -f /tmp/runs; sleep 0.3; }
login="/login:/usr/local/bin:/usr/bin"
conf=/home/dev/.config/environment.d/path.conf

for set in "/from/environment.d:/usr/bin" "/with a space:/usr/bin" "~/{a,b}:/usr/bin" "/a/colon/at/the/end:/usr/bin:"; do
    echo "PATH=\"$set\"" > "$conf"
    systemctl restart "user@$id.service"
    before="$(path)"
    start "$login"
    check "$set: programs of the session have it, hyprctl and what the login has more" \
        "$(seen)" "$OWN:$set:/login:/usr/local/bin $OWN/hyprctl"
    stop
    check "$set: as it was afterwards" "$(path)" "$before"
done
rm "$conf"
systemctl restart "user@$id.service"
before="$(path)"

start "$login"
kill_session
start "$login"
check "after one that was cut off everything is there once" "$(path)" "$OWN:$before:/login"
stop
check "and gone at the end" "$(path)" "$before"

as_dev systemctl --user set-environment PATH=/of/plasma:/usr/bin
start "$login"
stop
check "one that another desktop gave before is given back" "$(path)" "/of/plasma:/usr/bin"
newline=$'/two\nlines:/usr/bin'
as_dev systemctl --user set-environment "PATH=$newline"
before="$(path)"
start "$login"
stop
check "a folder with a line break too" "$(path)" "$before"
start "$login"
as_dev systemctl --user set-environment PATH=/of/gnome:/usr/bin
stop
check "one that another desktop gives meanwhile stays" "$(path)" "/of/gnome:/usr/bin"
start "$login"
as_dev systemctl --user set-environment "PATH=/of/gnome:$OWN:/usr/bin:"
stop
check "and loses MGEM's folder alone" "$(path)" "/of/gnome:/usr/bin:"

data() { as_dev systemctl --user show-environment | sed -n 's/^XDG_DATA_DIRS=//p'; }
as_dev systemctl --user unset-environment XDG_DATA_DIRS
own_data="$(data)"
start "$login" XDG_DATA_DIRS=/of/login:/usr/share
check "folders of programs that only the login has" "$(data)" "${own_data:+$own_data:}/of/login$([ -n "$own_data" ] || echo :/usr/share)"
stop
check "are taken away again" "$(data)" "$own_data"
as_dev systemctl --user set-environment XDG_DATA_DIRS=/of/plasma:/usr/share
start "/login::$login"
check "none that the login has, and an empty place in its PATH" "$(data) $(path)" \
    "/of/plasma:/usr/share $OWN:/of/gnome:/usr/bin::/login:/usr/local/bin"
stop
check "both as they were" "$(data) $(path)" "/of/plasma:/usr/share /of/gnome:/usr/bin:"
exit "$failed"
