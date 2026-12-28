#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the Drives window in a real MGEM session, and the menu entry for Gliff, with
# stand-ins for both. Runs inside a session on a screen of 1280 x 720 at scale 1, started by
# "dev session", which gives it "point", "click" and "type".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This starts a second shell, so it runs only in the container." >&2; exit 2; }
BIN=/tmp/homeport-bin
mkdir -p $BIN
cat > $BIN/homeport <<'SH'
#!/usr/bin/sh
cat <<'JSON'
{"format": 0, "drives": [
  {"name": "Maker Disk 2000", "size": 2000398934016, "spinning": true, "removable": false, "volumes": [
    {"device": "/dev/sda1", "uuid": "1", "label": "", "size": 1000000000000, "content": "", "encryption": "locked",
     "mounted_at": [], "system": false},
    {"device": "/dev/sda2", "uuid": "2", "label": "Music", "size": 1000000000000, "content": "btrfs",
     "encryption": "unlocked", "mounted_at": ["/data/music"], "system": false}]},
  {"name": "Fast Disk", "size": 1000204886016, "spinning": false, "removable": false, "volumes": [
    {"device": "/dev/nvme0n1p3", "uuid": "3", "label": "system", "size": 998000000000, "content": "btrfs",
     "encryption": "none", "mounted_at": ["/", "/home"], "system": true}]}],
 "mount_points": [{"path": "/data/music", "state": "mounted", "in_fstab": true, "marker": false},
  {"path": "/data/pictures", "state": "missing", "in_fstab": true, "marker": true}]}
JSON
SH
printf '#!/usr/bin/sh\ntouch /tmp/gliff-started\n' > $BIN/gliff
chmod +x $BIN/homeport $BIN/gliff

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }

# Opens the Control Panel at the fourth section, which is Connections when there is something for it.
panel() {
    "$@" mgem-control > /dev/null 2>&1 & sleep 2
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-control") | "\(.at[0]) \(.at[1])"')
    point $((x + 90)) $((y + 204)); click; sleep 0.5
}
open_tool() { point $((x + 636)) $((y + $1)); click; sleep 1.5; }

panel env; open_tool 93
check "without Homeport the Control Panel has no Drives" "$(titles | grep -c Drives)" 0
type -k Escape; sleep 0.5
hyprctl dispatch 'hl.dsp.window.close({ window = "class:^mgem-control$" })' > /dev/null; sleep 0.5
panel env "PATH=$BIN:$PATH"; grim /mgem/.project/tools/check/tmp-connections.png 2> /dev/null; open_tool 93
check "with it, the window opens" "$(titles)" "Control Panel Drives"
check "and floats" "$(hyprctl -j clients | jq '.[] | select(.title == "Drives").floating')" true
grim /tmp/drives-window.png
type -k Escape; sleep 0.5
check "Escape closes it" "$(titles)" "Control Panel"
open_tool 184
check "Remote starts Gliff" "$(ls /tmp/gliff-started)" /tmp/gliff-started
type -k Escape; sleep 0.5

mgem-drives > /dev/null 2>&1 & sleep 1.5; grim /tmp/no-homeport.png
# More than one colour in the upper part of the window means that there is a text.
check "without Homeport it says so" "$(titles) $(grim -t ppm -g "330,170 600x60" - | tail -c 108000 |
    od -An -v -tx1 -w3 | sort -u | head -2 | wc -l)" "Drives 2"
exit "$failed"
