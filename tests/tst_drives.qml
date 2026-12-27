// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Drives/Rules.js" as Rules
import "made_up_drives.js" as MadeUp

TestCase {
    name: "Drives"

    function found(...parts) {
        return Rules.parse(MadeUp.answer([].concat(...parts)));
    }

    // The last parts of the calls, such as "sdb1 Unmount".
    function calls(commands) {
        return commands.map(command => command[6].split("/").pop() + " " + command[8]).join(", ");
    }

    function test_kinds_data() {
        const usb = { ConnectionBus: "usb", Removable: true, MediaRemovable: true };
        return [
            { tag: "internal", drive: {}, kind: "disk" },
            { tag: "stick", drive: Object.assign({ Media: "thumb", MediaCompatibility: ["thumb"] }, usb), kind: "stick" },
            { tag: "usb disk", drive: { ConnectionBus: "usb", Removable: true }, kind: "stick" },
            { tag: "floppy", drive: Object.assign({ MediaCompatibility: ["floppy"] }, usb), kind: "floppy" },
            { tag: "floppy that does not say so", drive: Object.assign({ Size: 1474560 }, usb), kind: "floppy" },
            { tag: "720 KB", drive: Object.assign({ Size: 737280 }, usb), kind: "floppy" },
            { tag: "empty burner", drive: Object.assign({ MediaCompatibility: ["optical_cd", "optical_dvd"] }, usb), kind: "disc" },
            { tag: "card in a reader", drive: Object.assign({ Media: "flash_sd", MediaCompatibility: ["flash_sd"] }, usb), kind: "card" },
            { tag: "card in a slot", drive: { ConnectionBus: "sdio", Removable: true }, kind: "card" }
        ];
    }

    function test_kinds(row) {
        compare(Rules.kindOf(row.drive), row.kind);
    }

    function test_the_system_is_not_shown() {
        compare(found(MadeUp.systemDisk()).length, 0);
        const items = found(MadeUp.systemDisk(["/run/media/me/Other"]));
        compare(items.map(item => item.name), ["Other"], "a disk of one's own is, while it is mounted");
        compare(items[0].icon, "drive-harddisk");
        compare(calls(Rules.ejectCommands(items[0].drive)), "nvme0n1p3 Unmount", "nothing else on that disk");
    }

    function test_stick() {
        const [item] = found(MadeUp.stick());
        compare([item.name, item.icon, item.drive.mount], ["STICK", "drive-removable-media", ""]);
        compare(calls([Rules.mountCommand(item.drive)]), "sdb1 Mount");
        compare(Rules.ejectName(item.drive), "Eject");
        const [mounted] = found(MadeUp.stick(["/run/media/me/MY STICK é"]));
        compare(mounted.drive.mount, "file:///run/media/me/MY%20STICK%20%C3%A9");
        compare(mounted.uri, item.uri, "it stays selected when it is mounted");
        compare(calls(Rules.ejectCommands(mounted.drive)), "sdb1 Unmount, stick PowerOff");
    }

    function test_all_of_a_stick_is_ejected() {
        const items = found(MadeUp.stick(["/run/media/me/A"]), MadeUp.block("sdb2", "stick", { IdLabel: "B" },
            ["/run/media/me/B"], MadeUp.part));
        compare(items.map(item => item.name), ["STICK", "B"]);
        compare(calls(Rules.ejectCommands(items[1].drive)), "sdb1 Unmount, sdb2 Unmount, stick PowerOff");
    }

    function test_others_in_the_same_case_stay_on() {
        const [item] = found(MadeUp.stick([], { SiblingId: "case" }), MadeUp.drive("other", { SiblingId: "case" }));
        compare(calls(Rules.ejectCommands(item.drive)), "stick Eject");
        compare(Rules.ejectName(item.drive), "Eject");
    }

    function test_floppy() {
        const [empty] = found(MadeUp.floppy(null));
        compare([empty.name, empty.icon, empty.drive.usable], ["Floppy", "media-floppy", false], "shown without a disk");
        verify(empty.drive.looks);
        compare(Rules.ejectName(empty.drive), "");
        compare(calls([Rules.lookCommand(empty.drive)]), "sdc Rescan");
        const [item] = found(MadeUp.floppy(["/run/media/me/disk"]));
        compare(Rules.ejectName(item.drive), "Eject");
        compare(calls(Rules.ejectCommands(item.drive)), "sdc Unmount", "the drive stays on");
        verify(Rules.ejectedText(item).includes("button"));
    }

    function test_another_disk_is_not_the_same() {
        const disk = (label, uuid) => found(MadeUp.floppy([]).slice(0, 1), MadeUp.block("sdc", "mitsumi",
            { IdLabel: label, IdUUID: uuid, Size: 1474560 }, []))[0];
        verify(Rules.isSame(disk("LETTERS", "1"), disk("LETTERS", "1")));
        verify(!Rules.isSame(disk("LETTERS", "1"), disk("LETTERS", "2")));
        verify(!Rules.isSame(disk("LETTERS", ""), disk("BACKUP", "")));
        verify(Rules.isSame(found(MadeUp.floppy(null))[0], disk("LETTERS", "1")), "a disk put in since");
        verify(!Rules.isSame(found(MadeUp.stick())[0], disk("STICK", "")));
    }

    function test_disc() {
        compare(found(MadeUp.disc(false)).length, 0, "an empty drive tells when there is a disc");
        const [item] = found(MadeUp.disc(true));
        compare([item.name, item.icon], ["ALBUM", "media-optical"]);
        compare(Rules.ejectName(item.drive), "Eject");
        compare(calls(Rules.ejectCommands(item.drive)), "burner Eject");
    }

    function test_encrypted_stick() {
        const parts = MadeUp.stick().slice(0, 2), crypto = clear => MadeUp.block("sdb1", "stick", { IdUsage: "crypto" }, null,
            { Partition: {}, Encrypted: { CleartextDevice: clear } });
        const [locked] = found(parts, crypto("/"));
        verify(locked.drive.locked);
        compare(locked.emblem, "lock");
        const [open, ...rest] = found(parts, crypto(MadeUp.base + "block_devices/dm_2d9"), MadeUp.block("dm_2d9", "",
            { IdLabel: "Safe", CryptoBackingDevice: MadeUp.base + "block_devices/sdb1", HintSystem: true }, ["/run/media/me/Safe"]));
        compare(rest.length, 0, "the locked one is not shown as well");
        compare([open.name, open.icon], ["Safe", "drive-removable-media"]);
        compare(calls(Rules.ejectCommands(open.drive)), "dm_2d9 Unmount, sdb1 Lock, stick PowerOff");
    }

    function test_a_system_on_a_stick_is_left_alone() {
        const boot = MadeUp.block("sdb2", "stick", {}, ["/boot"], MadeUp.part);
        compare(found(MadeUp.stick(["/", "/home"]), boot).length, 0);
        const [own, ...rest] = found(MadeUp.stick(["/run/media/me/STICK"]), boot);
        compare(rest.length, 0);
        compare(calls(Rules.ejectCommands(own.drive)), "sdb1 Unmount", "the stick stays on");
        compare(Rules.ejectName(own.drive), "Unmount");
        compare(Rules.ejectedText(own), "", "nothing says that it can be taken out");
        compare(found(MadeUp.systemDisk(["/mnt/data", "/var"])).length, 0, "one place of the system is enough");
    }

    function test_ejectable() {
        const two = found(MadeUp.stick(["/run/media/me/A"]), MadeUp.block("sdb2", "stick", { IdLabel: "B" },
            ["/run/media/me/B"], MadeUp.part));
        const empty = found(MadeUp.floppy(null)), full = found(MadeUp.floppy(["/run/media/me/disk"]));
        const own = found(MadeUp.systemDisk(["/run/media/me/Other"]));
        compare(Rules.ejectable([...two, ...empty, ...own]).map(drive => drive.name), ["STICK, B"], "a stick once");
        compare(Rules.ejectable([...two, ...full]).length, 2);
        compare(Rules.ejectable([]), []);
        compare(Rules.holding(two, "file:///run/media/me/B/letters").name, "B");
        compare(Rules.holding(two, "file:///run/media/me/Bigger"), null);
        const [outer] = found(MadeUp.stick(["/mnt/x", "/mnt/a"])), inner = Object.assign({}, full[0]);
        inner.drive = Object.assign({}, inner.drive, { mounts: ["file:///mnt/a/b"] });
        compare(Rules.holding([outer, inner], "file:///mnt/a/b/c").name, inner.name, "the nearer one");
        compare(Rules.holding([inner, outer], "file:///mnt/a/c").name, "STICK", "by any of its places");
        compare(Rules.holding(empty, "file:///"), null, "one without a disk holds nothing");
    }

    function test_labels() {
        const name = label => found(MadeUp.drive("stick", { ConnectionBus: "usb" }), MadeUp.block("sdb", "stick",
            { IdLabel: label, Size: 8e9 }, []))[0].name;
        compare(name("Home"), "Home (drive)");
        compare(name(" trash "), "trash (drive)");
        compare(name("Ho\u200dme"), "Ho\u200dme (drive)", "a sign that is not seen does not hide it");
        verify(name("  ").startsWith("Stick 8"));
        compare(name("a\u202eb"), "a\ufffdb");
    }

    function test_what_can_be_taken_out() {
        const isFree = (...parts) => Rules.isFree(MadeUp.answer([].concat(...parts)), MadeUp.base + "drives/stick");
        const second = (values, mounts) => MadeUp.block("sdb2", "stick", values, mounts, MadeUp.part);
        verify(isFree(MadeUp.stick()));
        verify(isFree(MadeUp.disc(true)), "switched off, it is gone");
        verify(!isFree(MadeUp.stick(["/run/media/me/STICK"])));
        verify(!isFree(MadeUp.stick(), second({}, ["/home/me/b"])), "mounted where it has no icon");
        verify(!isFree(MadeUp.stick(), second({ IdUsage: "raid", IdType: "LVM2_member" }, null)), "part of a volume");
        verify(!Rules.isFree("", MadeUp.base + "drives/stick"), "no answer");
    }

    function test_many_partitions() {
        const parts = [];
        for (let i = 1; i <= 255; i++)
            parts.push(MadeUp.block("sdb" + i, "stick", { IdLabel: "P" + i }, [], MadeUp.part));
        compare(found(MadeUp.stick().slice(0, 2), parts).length, 8);
    }

    function test_answers_that_make_no_sense() {
        for (const text of ["", "{", "{}", "null", '{"data": []}'])
            verify(!(Rules.parse(text)?.length > 0), text);
        const odd = MadeUp.answer(MadeUp.stick()).replace(/block_devices\/sdb1/g, "--help");
        verify(Rules.parse(odd).every(item => !item.drive.block.includes("--")), "a path never becomes an option");
        compare(Rules.mountedAt('{"type": "s", "data": ["/run/media/me/A B"]}'), "file:///run/media/me/A%20B");
        compare(Rules.mountedAt('{"data": ["--x"]}'), "");
    }

    function test_reasons() {
        const reason = message => Rules.reasonFor("Call failed: " + message, "STICK");
        verify(reason("Error unmounting /dev/sdb1: target is busy").includes('still uses "STICK"'));
        verify(reason("Not authorized to perform operation").includes("permission"));
        verify(reason("Connection timed out").includes("Do not take it out"));
        const other = reason("Error mounting /dev/sdb1 at /run/media/me/x: BUSY: wrong fs type.\nmore");
        verify(!other.includes("still uses"), "a label does not choose the reason");
        verify(other.endsWith(": wrong fs type."), other);
    }
}
