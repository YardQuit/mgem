#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks when bin/mgem-session starts with the usual settings: after two ends by a fault, once. Hyprland, systemctl, the
# clock and others are stand-ins, and the home folder is made up. Mounts drives that are full or cannot be written to,
# so it runs only in a container that is thrown away: "dev network /mgem/tests/safe_start.sh".
set -uo pipefail
SESSION="$(cd "$(dirname "$0")/.." && pwd)/bin/mgem-session"
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ "$(id -u)" = 0 ] || { echo "This is for the root of a container." >&2; exit 2; }
WORK="$(mktemp -d)"
export WORK HOME="$WORK/home" XDG_RUNTIME_DIR="$WORK/run" PATH="$WORK/bin:$PATH" MGEM_MINUTE=2
unset XDG_STATE_HOME XDG_CONFIG_HOME XDG_CACHE_HOME WAYLAND_DISPLAY DISPLAY XDG_SESSION_ID
OWN=/usr/lib64/mgem/hyprland/bin
STATE="$HOME/.local/state/mgem"
failed=0
mkdir -p "$WORK/bin" "$OWN" "$HOME" "$XDG_RUNTIME_DIR"
trap 'umount "$STATE" "$XDG_RUNTIME_DIR" 2> /dev/null; rm -rf "$WORK"' EXIT

# Ends as the test has said in "end": by a fault, or as someone who logs out. It tells which settings it was given.
cat > "$OWN/Hyprland" <<'EOF'
#!/usr/bin/bash
case "${MGEM_USUAL:-}" in "") echo own ;; /nowhere) echo nowhere ;; *) echo usual ;; esac >> "$WORK/starts"
[ -z "${MGEM_USUAL:-}" ] || cp "$MGEM_USUAL/fault.txt" "$WORK/told" 2> /dev/null
echo "${MGEM_USUAL:-}" > "$WORK/folder"
echo "${MGEM_SHELL_PLAIN:-}" >> "$WORK/plain"
case "$(cat "$WORK/end")" in
    crash) kill -SEGV $$ ;;
    status) exit 3 ;;
    alone) exit 0 ;;
    late) sleep 2.5; kill -SEGV $$ ;;
    leave) touch "$XDG_RUNTIME_DIR/mgem-leaves"; exit 0 ;;
    crash-as-it-leaves) touch "$XDG_RUNTIME_DIR/mgem-leaves"; kill -SEGV $$ ;;
    stays) trap 'exit 1' TERM; touch "$WORK/stays"; while true; do sleep 0.05; done ;;
esac
EOF
printf '#!/usr/bin/sh\n[ "$*" = +%%s ] && cat "$WORK/clock" || exec /usr/bin/date "$@"\n' > "$WORK/bin/date"
for name in systemctl gsettings logger loginctl; do printf '#!/usr/bin/sh\n' > "$WORK/bin/$name"; done
chmod +x "$WORK"/bin/* "$OWN/Hyprland"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
afresh() { rm -f "$WORK/starts" "$WORK/told" "$STATE"/fault* "$XDG_RUNTIME_DIR"/mgem-fault* 2> /dev/null; echo 100000 > "$WORK/clock"; }
# Has sessions end within the same second, as with a login that is made by itself.
quick() { for end; do echo "$end" > "$WORK/end"; "$SESSION" > /dev/null 2>&1; done; paste -sd ' ' "$WORK/starts"; }
later() { echo $(($(cat "$WORK/clock") + $1)) > "$WORK/clock"; }
# Has sessions end like this, one after another and twenty seconds apart, and prints the settings that each had.
sessions() {
    for end; do
        echo "$end" > "$WORK/end"
        timeout 20 "$SESSION" > "$WORK/out" 2>&1 || echo "code $?" >> "$WORK/starts"
        later 20
    done
    paste -sd ' ' "$WORK/starts"
}

afresh
check "after two crashes the usual settings, and once only" "$(sessions crash crash leave leave)" "own own usual own"
check "what starts at the login by itself is told, that time only" "$(paste -sd , "$WORK/plain")" ",,1,"
afresh
check "also when both were in the same second" "$(quick crash crash leave)" "own own usual"
afresh
check "two more are needed for a second time" "$(sessions crash crash crash crash crash crash leave)" "own own usual own own usual own"
check "nothing of it is left" "$(ls "$STATE" "$XDG_RUNTIME_DIR" | grep -E 'faults|usual|leaves')" ""
afresh
check "an end with a status, or without a word, is one too" "$(sessions status alone leave)" "own own usual"
afresh
check "one that logs out is none" "$(sessions leave leave leave crash-as-it-leaves crash-as-it-leaves leave)" "own own own own own own"
afresh
check "a session that went well has the count begin again" "$(sessions crash leave crash leave)" "own own own own"
afresh
check "so has one that lasted" "$(sessions crash late crash leave)" "own own own own"
afresh
sessions crash crash > /dev/null; later 600
check "they do not count for ever" "$(sessions leave)" "own own own"
afresh
sessions crash crash > /dev/null; later -5000
check "nor when the clock was set back" "$(sessions leave)" "own own own"
afresh
sessions crash > /dev/null
for damage in "" "x" "99999999999999999999999" "-5" "$(printf '1\n%.0s' $(seq 3000))"; do
    echo "$damage" > "$STATE/faults"; echo leave > "$WORK/end"
    "$SESSION" > /dev/null 2>&1
done
check "a damaged count counts nothing" "$(paste -sd ' ' "$WORK/starts")" "own own own own own own"

# The computer is switched off: systemd tells all to end. Or there is no more power.
afresh
for how in TERM TERM KILL KILL; do
    rm -f "$WORK/stays"; echo stays > "$WORK/end"; later 20
    "$SESSION" > /dev/null 2>&1 & session=$!
    for _ in $(seq 100); do [ ! -e "$WORK/stays" ] || break; sleep 0.05; done
    kill "-$how" "$session"; wait "$session" 2> /dev/null
    [ "$how" = TERM ] || kill -KILL "$(grep -lzx "$OWN/Hyprland" /proc/[0-9]*/cmdline 2> /dev/null | cut -d / -f 3 | head -n 1)"
done
check "a computer that is switched off, or without power, is no fault" "$(sessions leave)" "own own own own own"

afresh
mkdir -p "$HOME/.config/mgem" "$HOME/.cache/hyprland" "$XDG_RUNTIME_DIR/hypr/one"
echo "mine" > "$HOME/.config/mgem/hyprland.lua"; echo "the last line" > "$XDG_RUNTIME_DIR/hypr/one/hyprland.log"
sessions crash crash leave > /dev/null
check "it can be read what went wrong" "$(grep -cE 'signal SEGV|hyprland.lua|the last line' "$WORK/told")" 3
check "the person's own file is as it was" "$(cat "$HOME/.config/mgem/hyprland.lua")" mine
check "the folder of that session is gone with it" "$(ls -d "$(cat "$WORK/folder")" 2>&1 | grep -c 'No such')" 1

# A home folder without room, or one that cannot be written to.
fill() { cat /dev/zero > "$1/filled" 2> /dev/null; for n in $(seq 200); do : > "$1/fill$n" || break; done 2> /dev/null; }
afresh; mount -t tmpfs -o size=16k,nr_inodes=20 tmpfs "$STATE" && fill "$STATE"
check "a full disk: it still counts" "$(sessions crash crash leave leave)" "own own usual own"
umount "$STATE"
afresh; echo 99990 > "$STATE/faults"; mount --bind "$STATE" "$STATE" && mount -o remount,ro,bind "$STATE"
check "a home that cannot be written to: it still counts" "$(sessions crash crash leave leave)" "own usual own own"
umount "$STATE"
afresh; printf '99980\n99990\n' > "$STATE/faults"; mount --bind "$STATE" "$STATE" && mount -o remount,ro,bind "$STATE"
check "and what cannot be taken away counts once" "$(sessions leave leave)" "usual own"
umount "$STATE"
# Neither there nor where the login has its files.
afresh; mount -t tmpfs -o size=16k,nr_inodes=20 tmpfs "$STATE" && fill "$STATE"
mount -t tmpfs -o size=16k,nr_inodes=20 tmpfs "$XDG_RUNTIME_DIR" && fill "$XDG_RUNTIME_DIR"
check "without room anywhere nothing is counted, and it starts" "$(sessions crash crash crash)" "own own own"
umount "$STATE"; printf '99980\n99990\n' > "$STATE/faults"
check "without room for the folder it has the usual settings too" "$(sessions leave)" "own own own nowhere"
exit "$failed"
