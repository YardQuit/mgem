#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the wallpaper in a real MGEM session. Runs inside a session on a screen of
# 1280 x 720 at scale 1, started by "dev session", which gives it "point", "click" and
# "type". The pictures are made in the container's own home folder.
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This makes files, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
colour() { grim -t ppm -g "$1,400 1x1" - | tail -c 3 | od -An -tu1 | xargs; }
# Whether the colour at a place is within 6 of another.
near() { paste -d ' ' <(colour "$1" | tr ' ' '\n') <(echo "$2" | tr ' ' '\n') |
    awk '{ d = $1 - $2; if (d > 6 || d < -6) off = 1 } END { print off ? "no" : "yes" }'; }
setting() { jq -r ".$1" ~/.config/mgem/settings.json; }

# From dark blue at the left to light yellow at the right, 64 to 192, in no theme's colours.
mkdir -p ~/Pictures
python3 -I - ~/Pictures/slope.png <<'PY'
import struct, sys, zlib
width, height = 1280, 692
row = b"\0" + b"".join(bytes((64 + x // 10, 64 + x // 10, 80 + x // 16)) for x in range(width))
part = lambda name, data: struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                              + part(b"IDAT", zlib.compress(row * height)) + part(b"IEND", b""))
PY
sum="$(md5sum ~/Pictures/slope.png)"
echo "no picture" > ~/Pictures/text.txt
head -c 200 ~/Pictures/slope.png > ~/Pictures/damaged.png
point 900 600

check "the desk has its colour" "$(near 640 '79 195 107')" yes
mgem wallpaper ~/Pictures/slope.png; sleep 1.2
check "a picture is shown in its own colours" "$(near 400 '104 104 105') $(near 1200 '184 184 155')" "yes yes"
mgem wallpaper-colours theme; sleep 1.2
check "dark is the theme's ink" "$(near 6 '0 0 0')" yes
check "the middle is the desk colour" "$(near 640 '79 195 107')" yes
check "light is the theme's paper" "$(near 1275 '250 250 250')" yes
grim /tmp/toned.png
mgem dark; sleep 1.2
check "it follows the theme" "$(near 640 '31 74 44')" yes
mgem light; mgem wallpaper-colours own; sleep 0.8

for wrong in text.txt none.png; do
    mgem wallpaper ~/Pictures/$wrong 2> /dev/null && echo "FAIL $wrong was taken" && failed=1
done
check "what is no picture is refused" "$(basename "$(setting wallpaper)")" slope.png
mgem wallpaper ~/Pictures/damaged.png
for _ in $(seq 25); do [ -n "$(titles)" ] && break; sleep 0.2; done
check "a damaged picture is told of" "$(titles)" Wallpaper
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.4
mgem wallpaper none; sleep 0.8
check "none gives the desk back" "$(near 640 '79 195 107')" yes

rm ~/Pictures/text.txt ~/Pictures/damaged.png
mgem-files ~/Pictures > /dev/null 2>&1 & sleep 1.5
read -r x y < <(hyprctl -j clients | jq -r '.[0].at | "\(.[0]) \(.[1])"')
point $((x + 60)) $((y + 70)); click right; sleep 0.4; grim /tmp/picture-menu.png
type -k Home -k Down -k Down -k Return; sleep 1
check "a picture is chosen in the file window" "$(basename "$(setting wallpaper)")" slope.png
check "the file is as it was" "$(md5sum ~/Pictures/slope.png)" "$sum"
grim /tmp/own.png
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.4
mgem-control > /dev/null 2>&1 & sleep 1.5; grim /tmp/control.png
exit "$failed"
