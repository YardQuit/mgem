#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that bin/mgem-session puts back what other desktops had as their colour
# scheme. Hyprland and gsettings are stand-ins, and the home folder is made up.
set -uo pipefail
SESSION="$(cd "$(dirname "$0")/.." && pwd)/bin/mgem-session"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK" SCHEME="$WORK/scheme" PATH="$WORK/bin:$PATH"
unset XDG_STATE_HOME XDG_CONFIG_HOME
SAVED="$WORK/.local/state/mgem/color-scheme.before"
failed=0

mkdir "$WORK/bin"
cat > "$WORK/bin/gsettings" <<'EOF'
#!/usr/bin/sh
case "$1" in
    get) cat "$SCHEME" ;;
    set) echo "'$4'" > "$SCHEME" ;;
    reset) echo "'default'" > "$SCHEME" ;;
esac
EOF
# Goes dark as mgem-shell would, then runs until the time is up or it is stopped.
cat > "$WORK/bin/start-hyprland" <<'EOF'
#!/usr/bin/sh
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
trap 'sleep 0.2; echo ended > "$HOME/ended"; exit' TERM
sleep "${LASTS:-0.1}" &
wait
EOF
chmod +x "$WORK"/bin/*

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

for before in "'default'" "'prefer-light'" "'prefer-dark'"; do
    echo "$before" > "$SCHEME"
    "$SESSION"
    check "logging out of $before" "$(cat "$SCHEME")" "$before"
    check "nothing is left behind" "$(ls "$SAVED" 2>/dev/null)" ""
done

echo "'prefer-light'" > "$SCHEME"
LASTS=20 "$SESSION" & session=$!
sleep 0.5
kill -TERM "$session"
wait "$session"
check "told to stop" "$(cat "$SCHEME")" "'prefer-light'"
check "after Hyprland has ended" "$(cat "$WORK/ended")" ended

# Cut off: dark is still set, and the saved value is there.
echo "'prefer-dark'" > "$SCHEME"
echo "'default'" > "$SAVED"
"$SESSION"
check "after a session that was cut off" "$(cat "$SCHEME")" "'default'"
exit "$failed"
