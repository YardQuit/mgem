#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that bin/mgem-session puts back the look that other desktops had chosen, ends the services and
# leaves nothing that would keep another desktop from starting.
# Hyprland and gsettings are stand-ins, and the home folder is made up.
set -uo pipefail
SESSION="$(cd "$(dirname "$0")/.." && pwd)/bin/mgem-session"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK" CHOSEN="$WORK/chosen" PATH="$WORK/bin:$PATH"
unset XDG_STATE_HOME XDG_CONFIG_HOME XDG_RUNTIME_DIR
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
# As mgem-shell leaves it behind after giving documents a font.
: > "$HOME/.local/state/mgem/document-font-name.chosen"
env | grep -E "^(LC_|MGEM_)" | sort | paste -sd " " > "$HOME/region"
for key in gtk-theme icon-theme color-scheme font-name monospace-font-name document-font-name; do
    gsettings set org.gnome.desktop.interface "$key" "of MGEM"
done
gsettings set org.gnome.desktop.wm.preferences button-layout ":"
trap 'sleep 0.2; echo ended > "$HOME/ended"; exit' TERM
sleep "${LASTS:-0.1}" &
wait
EOF
printf '#!/usr/bin/sh\nprintf "C\\nC.utf8\\nsv_SE\\nsv_SE.utf8\\n"\n' > "$WORK/bin/locale"
printf '#!/usr/bin/sh\necho "dbus $*" >> "$HOME/told"\n' > "$WORK/bin/dbus-update-activation-environment"
# systemd, which has a value of its own for the time.
cat > "$WORK/bin/systemctl" <<'EOF'
#!/usr/bin/sh
case "$2" in
    show-environment) printf 'LANG=en_GB.UTF-8\nLC_TIME=en_GB.UTF-8\nLC_NAME=x\n' ;;
    stop) echo "$*, $(cat "$HOME/ended" 2>/dev/null || echo "not ended")" >> "$HOME/stopped" ;;
    unset-environment)
        shift 2
        case " $* " in
            *" WAYLAND_DISPLAY "*) echo "$*, $(cat "$HOME/ended" 2>/dev/null || echo "not ended")" >> "$HOME/gone" ;;
            *) echo "systemd unset-environment $*" >> "$HOME/told" ;;
        esac ;;
    *) shift; echo "systemd $*" >> "$HOME/told" ;;
esac
EOF
chmod +x "$WORK"/bin/*

chosen() { (cd "$CHOSEN" && grep -r . . | sort); }
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

"$SESSION"
# The login screen takes a 1 for a password that was refused, and stays black.
check "ends without an error" "$?" 0
check "nothing chosen before" "$(chosen)" ""
check "nothing is left behind" "$(ls "$SAVED" "${SAVED%/*}"/*.chosen 2>/dev/null)" ""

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
check "services end before a session and after it" "$(tail -n 2 "$WORK/stopped")" \
    "--user stop mgem-session.target, not ended
--user stop --no-block mgem-session.target, ended"

screen="WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP QT_QPA_PLATFORMTHEME"
screen="$screen PINENTRY_BINARY"
check "another desktop finds nothing of the screen" "$(tail -n 2 "$WORK/gone" 2>/dev/null)" "$screen, not ended
$screen, ended"

sed 's/^wait$/exit 1/' "$WORK/bin/start-hyprland" > "$WORK/bin/failing"
mv "$WORK/bin/start-hyprland" "$WORK/bin/working"
mv "$WORK/bin/failing" "$WORK/bin/start-hyprland"
chmod +x "$WORK/bin/start-hyprland"
"$SESSION"
check "also when Hyprland ended with one" "$?" 0
mv "$WORK/bin/working" "$WORK/bin/start-hyprland"

# Killed, so that nothing is put back; the next session does it.
LASTS=1 "$SESSION" & session=$!
sleep 0.5
kill -KILL "$session"
wait "$session" 2>/dev/null
check "cut off" "$(cat "$CHOSEN/font-name")" "'of MGEM'"
"$SESSION"
check "after a session that was cut off" "$(chosen)" "$before"

region() { cat "$WORK/region"; }
told() { cat "$WORK/told" 2>/dev/null; }
export LANG=C.UTF-8
unset LC_ALL LC_TIME LC_NUMERIC LC_MONETARY LC_MEASUREMENT LC_PAPER
"$SESSION"
check "no region chosen" "$(region),$(told)" ","
echo > "$WORK/.local/state/mgem/region"
"$SESSION"
check "that of the system" "$(region),$(told)" ","
echo xx_YY > "$WORK/.local/state/mgem/region"
"$SESSION"
check "one that is not installed" "$(region),$(told)" ","
echo sv_SE > "$WORK/.local/state/mgem/region"
"$SESSION"
check "programs get the region" "$(region)" \
    "LC_MEASUREMENT=sv_SE.UTF-8 LC_MONETARY=sv_SE.UTF-8 LC_NUMERIC=sv_SE.UTF-8 LC_PAPER=sv_SE.UTF-8 LC_TIME=sv_SE.UTF-8 MGEM_SYSTEM_REGION=C.UTF-8"
parts="LC_TIME LC_NUMERIC LC_MONETARY LC_MEASUREMENT LC_PAPER"
back="systemd unset-environment $parts
systemd set-environment LC_TIME=en_GB.UTF-8"
check "and so does systemd, which then gets its own back" "$(told)" "dbus --systemd $parts
$back"
LASTS=1 "$SESSION" & session=$!
sleep 0.5
kill -KILL "$session"
wait "$session" 2>/dev/null
rm "$WORK/told"
echo > "$WORK/.local/state/mgem/region"
"$SESSION"
check "also after a session that was cut off" "$(told)" "$back"
exit "$failed"
