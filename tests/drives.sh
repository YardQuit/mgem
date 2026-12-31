#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the drives on the desktop in a real MGEM session, with a stick and a floppy
# drive that do not exist: busctl and gdbus are stand-ins. Runs inside a session on a
# screen of 1280 x 720 at scale 1, started by "dev session", which gives it "point",
# "click", "double" and "type". The parts can run in sessions side by side:
#   drives.sh use         opening and ejecting
#   drives.sh eject       from the menu in the bar, a file window and the terminal
#   drives.sh screens     another main screen while a drive is written to
#   drives.sh drop        dropping files on the icon of a drive
#   drives.sh waiting     the same when the drive is ejected, or another one is there by then
#   drives.sh changed     the same when the disk was changed
#   drives.sh unanswered  what is said when the disk service does not answer
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export DRIVES=/tmp/drives
mkdir -p "$DRIVES/bin" /run/media/dev/STICK/letters /run/media/dev/DISK

# What is there is told by files: stick, disk (in the floppy drive, with its label), and one for each
# mount. Unmounting lasts while there is one called writing. The floppy drive tells of its disk only after a Rescan, as the Mitsumi does.
cat > "$DRIVES/bin/busctl" <<'PY'
#!/usr/bin/python3 -I
import json, os, sys, time
state = os.environ["DRIVES"]
is_there = lambda name: os.path.exists(f"{state}/{name}")
# The shell asks logind too, about suspending and shutting down.
if "org.freedesktop.login1" in sys.argv:
    sys.exit(1)
service, base = "org.freedesktop.UDisks2.", "/org/freedesktop/UDisks2/"
path, method = sys.argv[6], sys.argv[8]
name = path.rsplit("/", 1)[-1]
if method != "GetManagedObjects":
    with open(f"{state}/calls", "a") as calls:
        print(name, method, file=calls)
values = lambda **its: {key: {"data": value} for key, value in its.items()}

def fail(text):
    sys.exit("Call failed: " + text)

def drive(name, **its):
    return {base + "drives/" + name: {service + "Drive": values(Removable=True, MediaRemovable=True, ConnectionBus="usb", **its)}}

def block(name, drive, mount=None, **its):
    found = {service + "Block": values(Drive=base + "drives/" + drive, HintSystem=False, HintIgnore=False,
                                       CryptoBackingDevice="/", **its)}
    if mount:
        found[service + "Filesystem"] = values(MountPoints=[list(mount.encode() + b"\0")] if is_there("mounted_" + name) else [])
    if name[-1].isdigit():
        found[service + "Partition"] = values(Number=1)
    return {base + "block_devices/" + name: found}

mounts = {"sdb1": "/run/media/dev/STICK", "sdc": "/run/media/dev/DISK"}
if method == "GetManagedObjects":
    if is_there("silent"):
        fail("Connection timed out")
    found = {}
    if is_there("stick"):
        found |= drive("stick", MediaCompatibility=["thumb"], MediaAvailable=True, MediaChangeDetected=True, Ejectable=True,
                       CanPowerOff=True, SiblingId="")
        found |= block("sdb", "stick", IdUsage="", IdLabel="", Size=8 * 10**9)
        found |= block("sdb1", "stick", mounts["sdb1"], IdUsage="filesystem", IdLabel="STICK", IdUUID="57-1C", Size=8 * 10**9)
    disk = is_there("noticed")
    label = open(f"{state}/noticed").read().strip() if disk else ""
    found |= drive("mitsumi", MediaCompatibility=["floppy"], MediaAvailable=disk, MediaChangeDetected=False,
                   Ejectable=False, CanPowerOff=True, SiblingId="")
    found |= block("sdc", "mitsumi", mounts["sdc"] if disk else None, IdUsage="filesystem" if disk else "", IdLabel=label, IdUUID=label,
                   Size=1474560 if disk else 0)
    print(json.dumps({"type": "a{oa{sa{sv}}}", "data": [found]}))
elif method == "Rescan":
    if is_there("disk"):
        open(f"{state}/noticed", "w").write(open(f"{state}/disk").read())
    elif is_there("noticed"):
        os.remove(f"{state}/noticed")
elif method == "Mount":
    open(f"{state}/mounted_{name}", "w")
    print(json.dumps({"type": "s", "data": [mounts[name]]}))
elif method == "Unmount":
    if is_there("in_use"):
        fail(f"Error unmounting /dev/{name}: target is busy")
    while is_there("writing"):
        time.sleep(0.1)
    os.remove(f"{state}/mounted_{name}")
    if is_there("silent_later"):
        os.rename(f"{state}/silent_later", f"{state}/silent")
elif method == "PowerOff":
    os.remove(f"{state}/{name}")
open(f"{state}/changes", "a").write("" if method in ("GetManagedObjects", "Rescan") else "changed\n")
PY
cat > "$DRIVES/bin/gdbus" <<'SH'
#!/usr/bin/sh
touch "$DRIVES/changes"
exec tail -n 0 -s 0.2 -F "$DRIVES/changes"
SH
# Another stick is in the place of the first while there is a file called other.
cat > "$DRIVES/bin/findmnt" <<'SH'
#!/usr/bin/sh
for folder; do :; done
case "$folder" in
    */STICK) [ -e "$DRIVES/mounted_sdb1" ] && if [ -e "$DRIVES/other" ]; then echo 0-0; else echo 57-1C; fi ;;
    */DISK) [ -e "$DRIVES/mounted_sdc" ] && cat "$DRIVES/noticed" ;;
esac
SH
# A copy lasts while there is a file called slow.
cat > "$DRIVES/bin/cp" <<'SH'
#!/usr/bin/sh
while [ -e "$DRIVES/slow" ]; do sleep 0.1; done
exec /usr/bin/cp "$@"
SH
chmod +x "$DRIVES"/bin/*

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
close() { hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.4; }
calls() { paste -sd, "$DRIVES/calls" 2>/dev/null; rm -f "$DRIVES/calls"; }
# Waits up to six seconds for an icon where there was none at first.
icon() { # its height, and how far to the right when not in the first column
    for _ in $(seq 30); do
        [ "$(grim -g "$((${2:-63} - 43)),$(($1 - 35)) 86x70" -t ppm - | md5sum)" = "$(grim_empty "$1")" ] || break; sleep 0.2
    done
    sleep 0.5
}
# The part of the desktop to the right, which has no icons.
grim_empty() { grim -g "600,$(($1 - 35)) 86x70" -t ppm - | md5sum; }
plug() { touch "$DRIVES/stick"; echo plugged >> "$DRIVES/changes"; sleep 1; }

# The session's own mgem-shell knows nothing of the stand-ins.
for process in /proc/[0-9]*; do
    if tr '\0' ' ' < "$process/cmdline" 2>/dev/null | grep -q 'apps/shell.qml'; then kill "${process#/proc/}"; fi
done
sleep 0.5
hyprctl eval "hl.exec_cmd('env DRIVES=$DRIVES PATH=$DRIVES/bin:$PATH mgem-shell')" > /dev/null
sleep 2
grim /tmp/empty.png

# The rows are 85 high and begin 14 below the bar: System, Home, Programs, then the drives by name.
use() {
    point 63 330; double; sleep 1.5
    check "an empty floppy drive says so" "$(titles) $(calls)" "Not opened sdc Rescan"
    grim /tmp/no-disk.png
    close

    touch "$DRIVES/disk"
    point 63 330; double; sleep 1.5
    check "a disk put in later is found and mounted" "$(calls)" "sdc Rescan,sdc Mount"
    check "and shown" "$(titles | grep -c 'DISK/')" 1
    close
    touch "$DRIVES/writing"
    point 63 330; click right; sleep 0.4; grim /tmp/eject-menu.png
    type -k Down -k Down -k Return; double; sleep 0.6
    check "while it is written it is not opened" "$(titles)" "Not yet"
    rm "$DRIVES/writing"; sleep 1
    check "and the message follows when it is done" "$(titles) $(calls)" "Ejected sdc Unmount"
    close
    double; sleep 2; close; calls > /dev/null
    click right; sleep 0.4; type -k Down -k Down -k Return; sleep 2
    check "it is ejected, and the drive stays on" "$(titles) $(calls)" "Ejected sdc Unmount"
    grim /tmp/ejected.png
    close

    plug; grim /tmp/plugged.png
    point 63 330; double; sleep 1.5
    check "a stick is mounted when it is opened" "$(calls)" "sdb1 Mount"
    close
    touch "$DRIVES/in_use"
    point 63 330; click right; sleep 0.4; type -k Down -k Down -k Return; sleep 2
    check "one in use is not taken away" "$(titles) $(calls)" "Not ejected sdb1 Unmount"
    grim /tmp/in-use.png
    close
    rm "$DRIVES/in_use"
    point 63 330; click right; sleep 0.4; type -k Down -k Down -k Return; sleep 2
    check "then it is ejected" "$(titles) $(calls)" "Ejected sdb1 Unmount,stick PowerOff"
}

eject() {
    local stick=/run/media/dev/STICK
    # Chooses the so manieth item of the Desk menu that begins with E.
    from_desk() {
        local keys=(); for _ in $(seq "$1"); do keys+=(e); done
        point 30 14; click; sleep 0.4; grim "/mgem/.project/tools/check/tmp-eject-$1.png" 2> /dev/null
        for key in "${keys[@]}"; do type "$key"; done
        type -k Return; sleep 2
    }
    touch "$DRIVES/disk" "$DRIVES/mounted_sdc"; echo DISK > "$DRIVES/noticed"; plug
    from_desk 1
    check "one drive is ejected from the bar" "$(titles) $(calls)" "Ejected stick PowerOff"
    close; plug; touch "$DRIVES/mounted_sdb1"; echo changed >> "$DRIVES/changes"; sleep 1
    from_desk 3; picture=$(calls | tr , '\n' | sort | paste -sd,)
    grim /mgem/.project/tools/check/tmp-ejected.png 2> /dev/null
    check "all of them at once, with one message" "$(titles) $picture" "Ejected sdb1 Unmount,sdc Unmount,stick PowerOff"
    close; plug; touch "$DRIVES/mounted_sdb1" "$DRIVES/in_use"; echo changed >> "$DRIVES/changes"; sleep 1
    check "the terminal says when there is no drive" "$(mgem eject ~ 2>&1)" "mgem: This is on no drive that can be taken out."
    env PATH="$DRIVES/bin:$PATH" mgem-files "file://$stick/letters" > /tmp/files.log 2>&1 &
    sleep 2; point 640 400; click right; sleep 0.4; type e; type -k Return; sleep 2
    check "the window stays with a drive in use" "$(titles) $(calls)" "Not ejected STICK/letters/ sdb1 Unmount"
    # Said while the message about the stick is there: both stay to be read.
    rm "$DRIVES/in_use"; touch "$DRIVES/mounted_sdc"; echo changed >> "$DRIVES/changes"; sleep 1
    mgem eject /run/media/dev/DISK; sleep 1; grim /mgem/.project/tools/check/tmp-both.png 2> /dev/null
    check "what is said of another drive does not take its place" "$(titles) $(calls)" "MGEM STICK/letters/ sdc Unmount"
    mgem eject "$stick/letters"; rmdir "$stick/letters" "$stick"; sleep 2
    check "and goes with one that is ejected" "$(titles) $(calls)" "Ejected sdb1 Unmount,stick PowerOff"
}

screens() {
    ask() { quickshell ipc --path /usr/share/mgem/apps/shell.qml call screens attempt "$1" 2> /dev/null | tail -n 1; }
    local as='"mode": "preferred", "scale": 1, "turn": 0, "x": null, "y": null'
    hyprctl output create headless SECOND > /dev/null; plug
    touch "$DRIVES/mounted_sdb1" "$DRIVES/writing"; echo changed >> "$DRIVES/changes"; sleep 1
    mgem eject /run/media/dev/STICK; sleep 0.5
    check "the screen stays on while a drive is written to" "$(ask "{\"WAYLAND-1\": {\"on\": false, $as}}" | cut -c1-9)" Something
    check "another one is made the main screen" "$(ask "{\"SECOND\": {\"on\": true, \"main\": true, $as}}")" ok
    sleep 1.6; type -k Return; sleep 0.8
    check "what was begun goes on" "$(titles) $(calls)" " sdb1 Unmount"
    rm "$DRIVES/writing"; sleep 2
    check "and tells of its end" "$(titles) $(calls)" "Ejected stick PowerOff"
    check "then the screen can go" "$(ask "{\"WAYLAND-1\": {\"on\": false, $as}}")" ok
}

# With the stick in, it comes before the floppy drive, and the file on the desktop after both.
drop() {
    local stick=/run/media/dev/STICK
    on() { ls "$1" | paste -sd,; }
    mkdir -p ~/Desktop; echo one > ~/Desktop/letter.txt
    plug; icon 500; grim /tmp/drop.png
    drag 63 500 63 415; sleep 1.5
    check "an empty floppy drive takes nothing and says so" "$(titles) $(calls)" "Not copied sdc Rescan"
    close
    drag 63 500 63 330; sleep 2; grim /tmp/dropped.png
    check "a stick is mounted for what is dropped on it" "$(titles) $(calls)" " sdb1 Mount"
    check "and gets a copy" "$(on "$stick") $(cat "$stick/letter.txt") $(on ~/Desktop)" "letter.txt,letters one letter.txt"
    echo two > ~/Desktop/letter.txt; sleep 0.5
    drag 63 500 63 330; sleep 2
    check "nothing is written over" "$(cat "$stick/letter.txt") $(titles | grep -c .)" "one 1"
    close
    rm "$stick/letter.txt"; rm "$DRIVES/mounted_sdb1"; touch "$DRIVES/silent"
    drag 63 500 63 330; sleep 2
    check "without an answer nothing is copied" "$(titles) $(on "$stick")" "Not copied letters"
    close
}

waiting() {
    local stick=/run/media/dev/STICK
    mkdir -p ~/Desktop; echo one > ~/Desktop/letter.txt
    echo two > ~/Desktop/page.txt
    plug; icon 75 173
    touch "$DRIVES/slow"
    drag 63 500 63 415; sleep 1; close; calls > /dev/null
    drag 63 500 63 330; sleep 1.5
    point 63 330; click right; sleep 0.4; type -k Down -k Down -k Return; sleep 1.5
    check "a drive is not ejected before the copy is there" "$(titles) $(calls)" "Not yet sdb1 Mount"
    grim /tmp/not-yet.png
    close
    # This one waits for the first, and the stick is another one by then.
    drag 173 75 63 330; sleep 1
    touch "$DRIVES/other"; rm "$DRIVES/slow"; sleep 2.5
    check "another stick in its place gets nothing" "$(titles) $(ls "$stick" | paste -sd,)" "Not opened letter.txt,letters"
    close; rm "$DRIVES/other"; calls > /dev/null
    point 63 330; click right; sleep 0.4; type -k Down -k Down -k Return; sleep 2
    check "then it is ejected" "$(titles) $(calls)" "Ejected sdb1 Unmount,stick PowerOff"
}

# Without the stick the floppy drive is at 330 and the file at 415.
changed() {
    local floppy=/run/media/dev/DISK
    mkdir -p ~/Desktop; echo one > ~/Desktop/letter.txt; icon 415
    echo LETTERS > "$DRIVES/noticed"; echo BACKUP > "$DRIVES/disk"; echo changed >> "$DRIVES/changes"; sleep 1
    drag 63 415 63 330; sleep 1.5
    check "another disk gets nothing" "$(titles) $(calls) $(ls "$floppy")" "Not copied sdc Rescan "
    close
    drag 63 415 63 330; sleep 2; grim /tmp/backup.png
    check "under its own name it does" "$(titles) $(calls) $(ls "$floppy")" " sdc Rescan,sdc Mount letter.txt"
}

unanswered() {
    touch "$DRIVES/disk"
    point 63 330; double; sleep 2; close; calls > /dev/null
    touch "$DRIVES/silent_later"
    click right; sleep 0.4; type -k Down -k Down -k Return; sleep 1.5
    check "without an answer nothing is said to be safe" "$(titles) $(calls)" "Not ejected sdc Unmount"
    close
    rm "$DRIVES/silent"; echo back >> "$DRIVES/changes"; sleep 1
    double; sleep 2; close; calls > /dev/null
    touch "$DRIVES/silent"
    click right; sleep 0.4; type -k Down -k Down -k Return; sleep 1.5
    check "nor is ejecting given up without a word" "$(titles) $(calls)" "Not ejected "
    close
    rm "$DRIVES/silent"; sleep 6
    click right; sleep 0.4; type -k Down -k Down -k Return; sleep 1.5
    check "the drives are read again by themselves" "$(titles) $(calls)" "Ejected sdc Unmount"
    close
}

case "${1:-}" in
    use | eject | screens | drop | waiting | changed | unanswered) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
