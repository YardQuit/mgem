#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that bin/mgem-session puts back the look that other desktops had chosen.
# Hyprland and gsettings are stand-ins, and the home folder is made up.
set -uo pipefail
SESSION="$(cd "$(dirname "$0")/.." && pwd)/bin/mgem-session"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK" CHOSEN="$WORK/chosen" PATH="$WORK/bin:$PATH"
unset XDG_STATE_HOME XDG_CONFIG_HOME
SAVED="$WORK/.local/state/mgem/interface.before"
failed=0

mkdir "$WORK/bin" "$CHOSEN"
# A file for each key that was chosen; without one the key has its usual value.
cat > "$WORK/bin/gsettings" <<'EOF'
#!/usr/bin/sh
case "$2 $3" in
    "org.gnome.desktop.wm.preferences button-layout") ;;
    *button-layout | *wm.preferences*) echo "no such key" >&2; exit 1 ;;
esac
case "$1" in
    get) cat "$CHOSEN/$3" 2>/dev/null || echo "'usual $3'" ;;
    set) case "$4" in "'"*) echo "$4" ;; *) echo "'$4'" ;; esac > "$CHOSEN/$3" ;;
    reset) rm -f "$CHOSEN/$3" ;;
esac
EOF
# Changes the look as mgem-shell would, then runs until the time is up or it is stopped.
cat > "$WORK/bin/start-hyprland" <<'EOF'
#!/usr/bin/sh
for key in gtk-theme icon-theme color-scheme font-name monospace-font-name; do
    gsettings set org.gnome.desktop.interface "$key" "of MGEM"
done
gsettings set org.gnome.desktop.wm.preferences button-layout ":"
trap 'sleep 0.2; echo ended > "$HOME/ended"; exit' TERM
sleep "${LASTS:-0.1}" &
wait
EOF
chmod +x "$WORK"/bin/*

chosen() { (cd "$CHOSEN" && grep -r . . | sort); }
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

"$SESSION"
check "nothing chosen before" "$(chosen)" ""
check "nothing is left behind" "$(ls "$SAVED" 2>/dev/null)" ""

echo "'prefer-dark'" > "$CHOSEN/color-scheme"
echo "'Some Sans Bold 11'" > "$CHOSEN/font-name"
echo "'close,minimize:'" > "$CHOSEN/button-layout"
before="$(chosen)"
"$SESSION"
check "some chosen before" "$(chosen)" "$before"

LASTS=20 "$SESSION" & session=$!
sleep 0.5
check "changed while it runs" "$(cat "$CHOSEN/font-name")" "'of MGEM'"
kill -TERM "$session"
wait "$session"
check "told to stop" "$(chosen)" "$before"
check "after Hyprland has ended" "$(cat "$WORK/ended")" ended

# Killed, so that nothing is put back; the next session does it.
LASTS=1 "$SESSION" & session=$!
sleep 0.5
kill -KILL "$session"
wait "$session" 2>/dev/null
check "cut off" "$(cat "$CHOSEN/font-name")" "'of MGEM'"
"$SESSION"
check "after a session that was cut off" "$(chosen)" "$before"
exit "$failed"
