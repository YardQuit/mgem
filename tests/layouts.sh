#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the keyboard layout in the menu bar in a real MGEM session. The keyboards are
# made up by a stand-in for hyprctl, since the container has none with several layouts.
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This starts a second shell, so it runs only in the container." >&2; exit 2; }
export LAYOUT=/tmp/layout
mkdir -p $LAYOUT/bin
echo 0 > $LAYOUT/index
cat > $LAYOUT/bin/hyprctl <<'SH'
#!/usr/bin/sh
case "$1" in
    devices) printf '{"keyboards": [{"name": "a-keyboard", "main": true, "layout": "us,us,se",
        "active_layout_index": %s}]}\n' "$(cat "$LAYOUT/index")" ;;
    switchxkblayout) echo "$2 $3" >> "$LAYOUT/calls" ;;
    *) PATH="${PATH#*:}" exec hyprctl "$@" ;;
esac
SH
chmod +x $LAYOUT/bin/hyprctl

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
seen() { grim -g "900,0 200x27" - | md5sum; }

one="$(seen)"
for process in /proc/[0-9]*; do
    if tr '\0' ' ' < "$process/cmdline" 2>/dev/null | grep -q 'apps/shell.qml'; then kill "${process#/proc/}"; fi
done
sleep 0.5
hyprctl eval "hl.exec_cmd('env LAYOUT=$LAYOUT PATH=$LAYOUT/bin:$PATH mgem-shell')" > /dev/null
sleep 2
several="$(seen)"
check "several layouts are shown" "$([ "$several" != "$one" ] && echo yes)" yes
grim /tmp/layout-us.png
echo 2 > $LAYOUT/index
type a # a key of another keyboard makes Hyprland tell of a layout
sleep 0.6
check "a switch is followed" "$([ "$(seen)" != "$several" ] && echo yes)" yes
grim /tmp/layout-se.png
point 1100 14; click; sleep 0.5
check "a click asks for the next" "$(cat $LAYOUT/calls 2>/dev/null)" "a-keyboard next"
exit "$failed"
