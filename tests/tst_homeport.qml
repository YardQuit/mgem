// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Homeport/Report.js" as Report

TestCase {
    name: "Homeport"

    function report(changes) {
        return JSON.stringify(Object.assign({ format: 0, drives: [
            { name: "Maker Disk", size: 2e12, spinning: true, removable: false, volumes: [
                { device: "/dev/sda1", uuid: "1", label: "", size: 1e12, content: "", encryption: "locked", mounted_at: [],
                    system: false },
                { device: "/dev/sda2", uuid: "2", label: "Data", size: 1e12, content: "btrfs", encryption: "unlocked",
                    mounted_at: ["/data"], system: false }
            ] },
            { name: "", size: 8e9, spinning: false, removable: true, volumes: [] }
        ], mount_points: [{ path: "/music", state: "missing", in_fstab: true, marker: false }] }, changes));
    }

    function test_lines() {
        const lines = Report.lines(report());
        compare(lines.map(line => line.kind).join(" "), "drive volume volume drive heading place");
        verify(lines[0].detail.endsWith("hard disk"));
        compare([lines[1].name, lines[1].state], ["/dev/sda1", "Locked"]);
        compare([lines[2].name, lines[2].state], ["Data", "On /data"]);
        verify(!lines[1].detail.includes("/dev"), "the device is not said twice");
        verify(lines[2].detail.startsWith("/dev/sda2, "));
        verify(lines[2].detail.endsWith("btrfs, encrypted"));
        compare([lines[3].name, lines[3].icon], ["Without a name", "drive-removable-media"]);
        compare(lines[5].state, "Its drive is missing");
    }

    function test_a_form_that_is_not_known() {
        for (const text of ["", "{", "null", "[]", report({ format: 1 }), report({ drives: 3 })])
            compare(Report.lines(text), null, text.slice(0, 30));
        compare(Report.lines(report({ drives: [null, { volumes: [null] }], mount_points: null })).length, 3);
    }

    function test_names_from_a_drive() {
        const lines = Report.lines(report({ drives: [{ name: "a\u202eb\nc", size: -1, volumes: [] }], mount_points: [] }));
        compare(lines[0].name, "a\ufffdb\ufffdc");
    }
}
