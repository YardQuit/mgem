#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks which lists of files clipboard.sh takes and when it says that they were cut. wl-copy
# and wl-paste are made up here: a folder has what is offered. Runs in "dev run".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This is for the container, which has a clipboard of its own." >&2; exit 2; }
work="$(mktemp -d)"
export XDG_RUNTIME_DIR="$work/run" CLIP="$work/clip" PATH="$work/bin:$PATH"
mkdir "$work/bin" "$XDG_RUNTIME_DIR" "$CLIP"
cat > "$work/bin/wl-copy" <<'SH'
#!/usr/bin/bash
[ "$1" = --clear ] && { rm -f "$CLIP/list"; exit; }
cat > "$CLIP/list.new"; mv "$CLIP/list.new" "$CLIP/list"
id="$(stat -c %i "$CLIP/list")"
while [ "$(stat -c %i "$CLIP/list" 2> /dev/null)" = "$id" ]; do sleep 0.05; done
SH
cat > "$work/bin/wl-paste" <<'SH'
#!/usr/bin/bash
[ "$1" = --list-types ] && { [ ! -e "$CLIP/list" ] || echo text/uri-list; exit; }
cat "$CLIP/list"
[ ! -e "$CLIP/stall" ] || sleep 20
SH
chmod +x "$work/bin/"*
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi; }
clip() { bash /mgem/qml/Mgem/Files/clipboard.sh "$@"; }
offer() { printf '%s\r\n' "$@" > "$CLIP/other"; mv "$CLIP/other" "$CLIP/list"; }
paste_it() { local said; said="$(clip paste)"; echo "$?" $said | tr -d '\r'; }

check "nothing is there" "$(paste_it)" 0
clip copy file:///a file:///b & sleep 0.3
check "a copy" "$(paste_it)" "0 copy file:///a file:///b"
clip cut file:///a file:///b & sleep 0.3
check "a cut" "$(paste_it)" "0 move file:///a file:///b"
check "that stays until the files are moved" "$(paste_it)" "0 move file:///a file:///b"
clip used
check "and is then over" "$(paste_it) $(ls "$XDG_RUNTIME_DIR")" "0 "
clip cut file:///a & sleep 0.3
offer file:///secret; sleep 0.2; clip used
check "what another program offers is copied" "$(paste_it) $(ls "$XDG_RUNTIME_DIR")" "0 copy file:///secret "
clip cut file:///a & sleep 0.2
clip cut file:///b & sleep 0.3
check "the last of two cuts counts" "$(paste_it)" "0 move file:///b"
clip used; sleep 0.2
printf '1\nfile:///a\r\n' > "$XDG_RUNTIME_DIR/mgem-cut"
offer file:///a
check "a note that is left over does not" "$(paste_it)" "0 copy file:///a"
yes file:///a | head -c 300000 > "$CLIP/list"
check "a list that is too long is not taken in part" "$(paste_it)" 1
for _ in $(seq 7000); do printf 'file:///文文文文文文文文文\n'; done > "$CLIP/list"
check "also when its letters are long ones" "$(paste_it)" 1
printf 'file:///home/Documents' > "$CLIP/list"; touch "$CLIP/stall"
check "nor one that stops in the middle of a name" "$(paste_it)" 1
rm -rf "$work"
exit "$failed"
