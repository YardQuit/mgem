#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that the computer's name can be changed in the Control Panel. Stand-ins for
# hostnamectl and uname have a name of their own, so that no real one is asked or changed:
#   computer_name.sh change   a name that is refused, and one that is taken
#   computer_name.sh busy     what happens while the password is asked for
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives it "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This is for the container, where nothing real is renamed." >&2; exit 2; }
state="$(mktemp -d)"
export STATE="$state"
mkdir "$state/bin"
echo first > "$state/name"; echo 0.5 > "$state/time"
cat > "$state/bin/hostnamectl" <<'SH'
#!/usr/bin/sh
echo "$* $LC_ALL $SYSTEMD_BUS_TIMEOUT" >> "$STATE/told"
sleep "$(cat "$STATE/time")"
[ ! -e "$STATE/refuse" ] || { echo "Could not set pretty hostname: Access denied" >&2; exit 1; }
echo "$3" > "$STATE/name"; echo done >> "$STATE/done"
SH
cat > "$state/bin/uname" <<'SH'
#!/usr/bin/sh
if [ "$1" = -n ]; then cat "$STATE/name"; else exec /usr/bin/uname "$@"; fi
SH
chmod +x "$state"/bin/*

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: '$2', not '$3'"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-name-$1.png" 2> /dev/null; }
told() { cat "$state/told" 2> /dev/null; rm -f "$state/told"; }
# Goes to the box and types a name in the place of what is there.
name() {
    type -M ctrl f -m ctrl; type "hostname"; type -k Return; sleep 0.3
    type -M ctrl a -m ctrl; type "$1"; type -k Return
}

PATH="$state/bin:$PATH" mgem-control > "$state/log" 2>&1 & sleep 2.5

change() {
    name "bad-"; picture misnamed
    check "a name that is none is not passed on" "$(told)" ""
    touch "$state/refuse"
    name "second"; sleep 0.8; picture refused
    check "hostnamectl is asked, and has time" "$(told)" "--static set-hostname second C.UTF-8 300"
    check "without the password nothing changes" "$(cat "$state/name")" first
    rm "$state/refuse"
    name "third-1"; sleep 1.2; picture changed
    check "the name is changed" "$(told) $(cat "$state/name")" "--static set-hostname third-1 C.UTF-8 300 third-1"
    # With the new name shown, that name is nothing to change.
    name "third-1"; sleep 0.8
    check "the page knows the new name" "$(told)" ""
}

busy() {
    echo 6 > "$state/time"; rm -f "$state/done"
    name "fourth"; type "x"; type -k Return; type -k Return; sleep 0.3; picture busy
    check "one change at a time" "$(told)" "--static set-hostname fourth C.UTF-8 300"
    # polkit takes its prompt away when the one who asked has gone.
    type -k Escape; sleep 0.6
    check "the window closes meanwhile" "$(hyprctl -j clients | jq length)" 0
    sleep 4
    check "and what it asked for ends with it" "$(cat "$state/done" 2> /dev/null) $(cat "$state/name")" " first"
}

case "${1:-}" in
    change | busy) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
grep -E 'ERROR|qml' "$state/log" | grep -v pipewire
exit "$failed"
