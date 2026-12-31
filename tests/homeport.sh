#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the Drives window in a real MGEM session, and the menu entry for Gliff, with
# stand-ins for both:
#   homeport.sh           the window, the menu entry, and Homeport missing
#   homeport.sh follow    a stick put in, mounted and taken out while the window is open
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by
# "dev session", which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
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
if [ "${1:-}" = follow ]; then
    # What there is stands in a file, and gdbus tells of each line in another.
    export STATE=/tmp/follow
    mkdir -p $STATE
    cat > $BIN/homeport <<'SH'
#!/usr/bin/sh
cat "$STATE/drives"
echo read >> "$STATE/reads"
sleep "$(cat "$STATE/slow" 2>/dev/null || echo 0)"
SH
    printf '#!/usr/bin/sh\necho $$ > $STATE/watcher\nexec tail -n 0 -s 0.1 -F "$STATE/changes" 2>/dev/null\n' > $BIN/gdbus
    chmod +x $BIN/gdbus
    disk='{"name": "Fast Disk", "size": 1000204886016, "spinning": false, "removable": false, "volumes": []}'
    stick() { echo "{\"name\": \"Stick\", \"size\": 31000000000, \"spinning\": false, \"removable\": true, \"volumes\": [
        {\"device\": \"/dev/sdb1\", \"label\": \"LETTERS\", \"size\": 31000000000, \"content\": \"exfat\",
         \"encryption\": \"none\", \"mounted_at\": [$1], \"system\": false}]}"; }
    there() { (IFS=,; echo "{\"format\": 0, \"drives\": [$*], \"mount_points\": []}") > $STATE/drives; }
    tell() { for _ in 1 2 3 4 5; do echo changed >> $STATE/changes; done; }
    shot() { grim -g "$(hyprctl -j clients | jq -r '.[] | select(.title == "Drives") | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"')" -t ppm - > "$1"; }
    # Whether two pictures are the same but for a shade: letters are not drawn alike each time.
    alike() { [ "$(cmp -l "$1" "$2" | awk 'function of(o) { return substr(o, length(o)) + 8 * substr(o, length(o) - 1, 1) + 64 * substr(o, length(o) - 2, 1) }
        { by = of("00" $2) - of("00" $3); if (by > 40 || by < -40) n++ } END { print n + 0 }')" -lt 30 ]; }
    # Keeps the window as it is once two pictures of it are alike.
    look() {
        shot "/tmp/$1"
        for _ in $(seq 20); do sleep 0.2; shot /tmp/now; ! alike "/tmp/$1" /tmp/now || break; mv /tmp/now "/tmp/$1"; done
    }
    same() { if alike "/tmp/$2" "/tmp/$3"; then echo "PASS $1"; else echo "FAIL $1"; failed=1; fi; }
    differs() { if alike "/tmp/$2" "/tmp/$3"; then echo "FAIL $1"; failed=1; else echo "PASS $1"; fi; }
    touch $STATE/changes
    there "$disk"
    PATH="$BIN:$PATH" mgem-drives > /dev/null 2>&1 &
    sleep 2.5; look without; before=$(wc -l < $STATE/reads)
    there "$disk" "$(stick '')"; tell; sleep 1.5; look put_in
    differs "a stick put in is shown" put_in without
    check "after one reading" $(($(wc -l < $STATE/reads) - before)) 1
    there "$disk" "$(stick '"/run/media/dev/LETTERS"')"; tell; sleep 1.5; look mounted
    differs "and where it is mounted" mounted put_in
    grim /mgem/.project/tools/check/tmp-drives-follow.png 2> /dev/null
    # It is taken out while the drives are being read.
    echo 1.5 > $STATE/slow; tell; sleep 0.8
    there "$disk"; tell; sleep 4
    look gone
    same "one that is taken out during a reading goes" gone without
    rm $STATE/slow
    # The program that tells of changes ends.
    kill "$(cat $STATE/watcher)"
    there "$disk" "$(stick '')"; sleep 6.5
    look again
    same "without word of changes it looks by itself" again put_in
    exit "$failed"
fi
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }

# Opens the Control Panel and goes to a program's line by typing for it, then presses its button.
panel() { "$@" mgem-control > /dev/null 2>&1 & sleep 2; }
open_tool() { type -M ctrl f -m ctrl; type "$1"; type -k Return; sleep 0.3; type -k space; sleep 1.5; }

panel env; open_tool Drives
check "without Homeport the Control Panel has no Drives" "$(titles | grep -c Drives)" 0
hyprctl dispatch 'hl.dsp.window.close({ window = "class:^mgem-control$" })' > /dev/null; sleep 0.5
panel env "PATH=$BIN:$PATH"; open_tool Drives; grim /mgem/.project/tools/check/tmp-connections.png 2> /dev/null
check "with it, the window opens" "$(titles)" "Control Panel Drives"
check "and floats" "$(hyprctl -j clients | jq '.[] | select(.title == "Drives").floating')" true
grim /tmp/drives-window.png
type -k Escape; sleep 0.5
check "Escape closes it" "$(titles)" "Control Panel"
open_tool Remote
check "Remote starts Gliff" "$(ls /tmp/gliff-started)" /tmp/gliff-started
type -k Escape; sleep 0.5

mgem-drives > /dev/null 2>&1 & sleep 1.5; grim /tmp/no-homeport.png
# More than one colour in the upper part of the window means that there is a text.
check "without Homeport it says so" "$(titles) $(grim -t ppm -g "330,170 600x60" - | tail -c 108000 |
    od -An -v -tx1 -w3 | sort -u | head -2 | wc -l)" "Drives 2"
exit "$failed"
