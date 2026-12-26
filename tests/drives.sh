#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the drives on the desktop in a real MGEM session, with a stick and a floppy
# drive that do not exist: busctl and gdbus are stand-ins. Runs inside a session on a
# screen of 1280 x 720 at scale 1, started by "dev session", which gives it "point",
# "click", "double" and "type". The parts can run in sessions side by side:
#   drives.sh use         opening and releasing
#   drives.sh unanswered  what is said when the disk service does not answer
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This is for the container, which has no drives." >&2; exit 2; }
export DRIVES=/tmp/drives
mkdir -p "$DRIVES/bin" /run/media/dev/STICK/letters /run/media/dev/DISK

# What is there is told by files: stick, disk (in the floppy drive), and one for each
# mount. Unmounting lasts while there is one called writing. The floppy drive tells of its disk only after a Rescan, as the Mitsumi does.
cat > "$DRIVES/bin/busctl" <<'PY'
#!/usr/bin/python3 -I
import json, os, sys, time
state = os.environ["DRIVES"]
is_there = lambda name: os.path.exists(f"{state}/{name}")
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
        found |= block("sdb1", "stick", mounts["sdb1"], IdUsage="filesystem", IdLabel="STICK", Size=8 * 10**9)
    disk = is_there("noticed")
    found |= drive("mitsumi", MediaCompatibility=["floppy"], MediaAvailable=disk, MediaChangeDetected=False,
                   Ejectable=False, CanPowerOff=True, SiblingId="")
    found |= block("sdc", "mitsumi", mounts["sdc"] if disk else None, IdUsage="filesystem" if disk else "", IdLabel="",
                   Size=1474560 if disk else 0)
    print(json.dumps({"type": "a{oa{sa{sv}}}", "data": [found]}))
elif method == "Rescan":
    if is_there("disk"):
        open(f"{state}/noticed", "w")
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
chmod +x "$DRIVES"/bin/*

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
close() { hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.4; }
calls() { paste -sd, "$DRIVES/calls" 2>/dev/null; rm -f "$DRIVES/calls"; }
plug() { touch "$DRIVES/stick"; echo plugged >> "$DRIVES/changes"; sleep 1; }

# The session's own mgem-shell knows nothing of the stand-ins.
for process in /proc/[0-9]*; do
    if tr '\0' ' ' < "$process/cmdline" 2>/dev/null | grep -q 'apps/shell.qml'; then kill "${process#/proc/}"; fi
done
sleep 0.5
hyprctl eval "hl.exec_cmd('env DRIVES=$DRIVES PATH=$DRIVES/bin:$PATH mgem-shell')" > /dev/null
sleep 2
grim /tmp/empty.png

# The rows are 85 high and begin 14 below the bar: System, Home, then the drives by name.
use() {
    point 63 245; double; sleep 1.5
    check "an empty floppy drive says so" "$(titles) $(calls)" "Not opened sdc Rescan"
    grim /tmp/no-disk.png
    close

    touch "$DRIVES/disk"
    point 63 245; double; sleep 1.5
    check "a disk put in later is found and mounted" "$(calls)" "sdc Rescan,sdc Mount"
    check "and shown" "$(titles | grep -c 'DISK/')" 1
    close
    touch "$DRIVES/writing"
    point 63 245; click right; sleep 0.4; grim /tmp/release-menu.png
    type -k Down -k Down -k Return; double; sleep 0.6
    check "while it is written it is not opened" "$(titles)" "Not yet"
    rm "$DRIVES/writing"; sleep 1
    check "and the message follows when it is done" "$(titles) $(calls)" "Released sdc Unmount"
    close
    double; sleep 2; close; calls > /dev/null
    click right; sleep 0.4; type -k Down -k Down -k Return; sleep 2
    check "it is released, and the drive stays on" "$(titles) $(calls)" "Released sdc Unmount"
    grim /tmp/released.png
    close

    plug; grim /tmp/plugged.png
    point 63 245; double; sleep 1.5
    check "a stick is mounted when it is opened" "$(calls)" "sdb1 Mount"
    close
    touch "$DRIVES/in_use"
    point 63 245; click right; sleep 0.4; type -k Down -k Down -k Return; sleep 2
    check "one in use is not taken away" "$(titles) $(calls)" "Not released sdb1 Unmount"
    grim /tmp/in-use.png
    close
    rm "$DRIVES/in_use"
    point 63 245; click right; sleep 0.4; type -k Down -k Down -k Return; sleep 2
    check "then it is released" "$(titles) $(calls)" "Released sdb1 Unmount,stick PowerOff"
}

unanswered() {
    touch "$DRIVES/disk"
    point 63 245; double; sleep 2; close; calls > /dev/null
    touch "$DRIVES/silent_later"
    click right; sleep 0.4; type -k Down -k Down -k Return; sleep 1.5
    check "without an answer nothing is said to be safe" "$(titles) $(calls)" "Not released sdc Unmount"
    close
    rm "$DRIVES/silent"; echo back >> "$DRIVES/changes"; sleep 1
    double; sleep 2; close; calls > /dev/null
    touch "$DRIVES/silent"
    click right; sleep 0.4; type -k Down -k Down -k Return; sleep 1.5
    check "nor is a release given up without a word" "$(titles) $(calls)" "Not released "
    close
    rm "$DRIVES/silent"; sleep 6
    click right; sleep 0.4; type -k Down -k Down -k Return; sleep 1.5
    check "the drives are read again by themselves" "$(titles) $(calls)" "Released sdc Unmount"
    close
}

case "${1:-}" in
    use | unanswered) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
