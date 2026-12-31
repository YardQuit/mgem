#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks what "homeport list" answers, with a UDisks that is made up on a bus of its own:
homeport_list.py PROGRAM. Run in a container: the mount points are read from the system."""
import contextlib
import os
import subprocess
import sys
import tempfile
import time
import unicodedata

from gi.repository import Gio, GLib

ROOT = "/org/freedesktop/UDisks2"
BLOCKS, DRIVES = ROOT + "/block_devices/", ROOT + "/drives/"
PREFIX = "org.freedesktop.UDisks2."
XML = """<node><interface name="org.freedesktop.DBus.ObjectManager"><method name="GetManagedObjects">
<arg type="a{oa{sa{sv}}}" direction="out"/></method></interface></node>"""
CONFIG = """<busconfig><type>system</type><listen>unix:path={}</listen><auth>EXTERNAL</auth>
<policy context="default"><allow user="*"/><allow own="*"/><allow send_destination="*"/>
<allow receive_sender="*"/></policy></busconfig>"""
FLAGS = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
MISSING = ("homeport: UDisks is not installed or cannot start. Homeport needs it; "
           "the package is often called udisks2.\n")
HOSTILE = "a\x1b]0;b\x07\nc\x7f\x9b\u202e\u2028z <&> \"\\"

failed = 0


def check(what, found, expected):
    global failed
    if found == expected:
        print(f"PASS {what}")
    else:
        failed = 1
        print(f"FAIL {what}: {found!r}, not {expected!r}")


def name(text):
    return GLib.Variant("ay", text.encode() + b"\0")


def block_path(device):
    """UDisks' path of a block device, in whose name only letters, digits and _ may stand."""
    return BLOCKS + device.replace("-", "_2d")


class Objects(dict):
    """What UDisks would know, made up one drive or block device at a time."""

    def drive(self, drive, vendor="", model="", serial="", size=0, rate=0, removable=False, medium=False):
        self[DRIVES + drive] = {PREFIX + "Drive": {
            "Vendor": GLib.Variant("s", vendor), "Model": GLib.Variant("s", model),
            "Serial": GLib.Variant("s", serial), "Size": GLib.Variant("t", size),
            "RotationRate": GLib.Variant("i", rate), "Removable": GLib.Variant("b", removable),
            "MediaRemovable": GLib.Variant("b", medium), "Seat": GLib.Variant("s", "seat0"),
            "TimeDetected": GLib.Variant("t", 1), "MediaCompatibility": GLib.Variant("as", [])}}

    def block(self, device, drive=None, size=2_000_398_934_016, usage="filesystem", kind="ext4", label="",
              backing=None, table=None, mounted=None, hidden=False):
        interfaces = {PREFIX + "Block": {
            "Device": name("/dev/" + device), "PreferredDevice": name("/dev/" + device),
            "Symlinks": GLib.Variant("aay", [b"/dev/disk/by-id/x\0"]),
            "Configuration": GLib.Variant("a(sa{sv})", [("fstab", {"dir": name("/mnt/x")})]),
            "Drive": GLib.Variant("o", DRIVES + drive if drive else "/"), "Size": GLib.Variant("t", size),
            "IdUsage": GLib.Variant("s", usage), "IdType": GLib.Variant("s", kind),
            "IdLabel": GLib.Variant("s", label), "IdUUID": GLib.Variant("s", "uuid-" + device),
            "CryptoBackingDevice": GLib.Variant("o", block_path(backing) if backing else "/"),
            "HintIgnore": GLib.Variant("b", hidden), "DeviceNumber": GLib.Variant("t", 2049),
            "UserspaceMountOptions": GLib.Variant("as", [])}}
        if table == "itself":
            interfaces[PREFIX + "PartitionTable"] = {
                "Type": GLib.Variant("s", "gpt"), "Partitions": GLib.Variant("ao", [])}
        elif table:
            interfaces[PREFIX + "Partition"] = {
                "Table": GLib.Variant("o", block_path(table)), "Number": GLib.Variant("u", 1),
                "Offset": GLib.Variant("t", 1 << 20)}
        if mounted is not None:
            interfaces[PREFIX + "Filesystem"] = {
                "MountPoints": GLib.Variant("aay", [at.encode() + b"\0" for at in mounted])}
        if device.startswith("loop"):
            interfaces[PREFIX + "Loop"] = {"BackingFile": name("/x.img")}
        self[block_path(device)] = interfaces


def computer():
    """A system disk, the drives of Homeport's test machine and what is to be left out."""
    all = Objects()
    all.drive("system", "", "Samsung SSD 990 PRO", "S1", 1_000_204_886_016)
    all.block("nvme0n1", "system", usage="", kind="", table="itself")
    all.block("nvme0n1p1", "system", 629_145_600, kind="vfat", label="EFI", table="nvme0n1",
              mounted=["/boot/efi"])
    all.block("nvme0n1p2", "system", 1_073_741_824, table="nvme0n1", mounted=["/boot"])
    all.block("nvme0n1p3", "system", 998_000_000_000, "crypto", "crypto_LUKS", table="nvme0n1")
    all.block("dm-0", size=998_000_000_000, kind="btrfs", label="fedora", backing="nvme0n1p3",
              mounted=["/var", "/var/home", "/sysroot", "/a-b", "/a/c"])
    all.block("nvme0n1p10", "system", 1_000_000, "", "", table="nvme0n1")
    for drive, device in [("home", "vda"), ("ext4", "vdb"), ("oldroot", "vdc"), ("btrfs", "vdd"),
                          ("xfs", "vde"), ("f2fs", "vdf"), ("fat", "vdg"), ("exfat", "vdz"), ("ntfs", "vdaa")]:
        all.drive(drive, serial=" hp-" + drive + " ", size=1_500_000_000)
    all.block("vda", "home", 1_500_000_000, "crypto", "crypto_LUKS")
    all.block("vdb", "ext4", 1_500_000_000, "crypto", "crypto_LUKS")
    all.block("dm-1", size=1_500_000_000, label="home_ext4", backing="vdb", mounted=[])
    all.block("vdc", "oldroot", 1_500_000_000, label="oldroot", mounted=["/mnt/old", "/mnt/also"])
    all.block("vdd", "btrfs", 1_500_000_000, kind="btrfs", label="data_btrfs", mounted=[])
    all.block("vde", "xfs", 999_960_000, kind="xfs", label="data_xfs")
    all.block("vdf", "f2fs", 1500, kind="f2fs", label="data_f2fs")
    all.block("vdg", "fat", 1_500_000_000, kind="vfat", label="DATA_FAT", table="itself")
    all.block("vdg1", "fat", 1_500_000_000, kind="vfat", table="vdg")
    all.block("vdz", "exfat", 999, kind="exfat", label="data_exfat")
    all.block("vdaa", "ntfs", 1_500_000_000, kind="ntfs", label="data_ntfs räka")
    all.drive("usb", "Kingston", "DataTraveler ", size=0, removable=True)
    all.block("sdb", "usb", 8_000_000_000, "", "")
    all.drive("disk", " WD ", "Red", size=4_000_787_030_016, rate=-1, medium=True)
    all.block("sda", "disk", 4_000_787_030_016, "raid", "linux_raid_member")
    all.block("md0", size=4_000_000_000_000, label="raid")
    all.block("zram0", size=8_000_000_000, usage="other", kind="swap")
    all.block("loop0", size=100_000, kind="squashfs")
    all.block("sr0", "usb", 700_000_000, kind="iso9660")
    all.block("sdc", "disk", 0)
    all.block("sdd", "disk", hidden=True)
    return all


def hostile():
    all = Objects()
    all.drive("d", HOSTILE, HOSTILE, size=1000)
    all.block("sdb", "d", kind=HOSTILE, label=HOSTILE, mounted=["/mnt/" + HOSTILE])
    return all


def steers(character):
    """Whether a character could move about on a terminal or turn the order of what is read."""
    return unicodedata.category(character) in ("Cc", "Zl", "Zp") or unicodedata.bidirectional(character) in (
        "LRE", "RLE", "PDF", "LRO", "RLO", "LRI", "RLI", "FSI", "PDI")


def run(program, arguments, address):
    """Returns what a run of the command ended with and wrote, while the bus is served."""
    process = subprocess.Popen([program, *arguments], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                               env=dict(os.environ, DBUS_SYSTEM_BUS_ADDRESS=address))
    end = time.monotonic() + 40
    while process.poll() is None and time.monotonic() < end:
        GLib.MainContext.default().iteration(False)
        time.sleep(0.001)
    if process.poll() is None:
        process.kill()
    status = process.wait()
    out, problems = process.communicate()
    return status, out.decode("utf-8", "surrogateescape"), problems.decode("utf-8", "surrogateescape")


@contextlib.contextmanager
def own_bus():
    """Starts a bus of its own and returns its address."""
    with tempfile.TemporaryDirectory() as folder:
        config = os.path.join(folder, "bus.conf")
        with open(config, "w") as out:
            out.write(CONFIG.format(os.path.join(folder, "bus")))
        daemon = subprocess.Popen(["dbus-daemon", "--config-file=" + config, "--nofork", "--print-address"],
                                  stdout=subprocess.PIPE, text=True)
        try:
            yield daemon.stdout.readline().strip()
        finally:
            daemon.kill()
            daemon.wait()


def udisks(address, shown):
    """Takes UDisks' name on the bus. It answers with shown["objects"], or refuses where
    shown["refuse"] is set. Returns the connection, which holds the name."""
    bus = Gio.DBusConnection.new_for_address_sync(address, FLAGS)

    def called(_bus, _sender, _path, _interface, _method, _given, invocation):
        if shown["refuse"]:
            invocation.return_dbus_error("org.freedesktop.UDisks2.Error.Failed", "No\x1b[2J")
        else:
            invocation.return_value(GLib.Variant("(a{oa{sa{sv}}})", (shown["objects"],)))

    interface = Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0]
    bus.register_object(ROOT, interface, called, None, None)
    bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                  GLib.Variant("(su)", ("org.freedesktop.UDisks2", 0)), None, Gio.DBusCallFlags.NONE, 5000, None)
    return bus


def checks(program, address):
    status, out, problems = run(program, ["list"], address)
    check("without UDisks it says that it needs it", (status, out, problems), (1, "", MISSING))

    shown = {"objects": Objects(), "refuse": False}
    bus = udisks(address, shown)
    expected = os.path.join(os.path.dirname(os.path.abspath(__file__)), "homeport_list")

    for what, objects in [("no drives", Objects()), ("a computer", computer()), ("hostile names", hostile())]:
        shown["objects"] = objects
        for arguments, kind in ((["list"], "txt"), (["list", "--json"], "json")):
            status, out, problems = run(program, arguments, address)
            said = f"{what}: {' '.join(arguments)}"
            check(f"{said} ends well", (status, problems), (0, ""))
            check(f"{said} steers no terminal", [c for c in out if c != "\n" and steers(c)], [])
            if what == "a computer":
                with open(os.path.join(expected, "computer." + kind), encoding="utf-8") as kept:
                    check(f"{said} is as kept", out, kept.read())

    shown["refuse"] = True
    status, out, problems = run(program, ["list"], address)
    check("a refusal is passed on, and steers no terminal",
          (status, out, problems),
          (1, "", "homeport: UDisks did not answer: org.freedesktop.UDisks2.Error.Failed: No\ufffd[2J\n"))
    bus.close_sync(None)


def main(program):
    with own_bus() as address:
        checks(program, address)
    return failed


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
