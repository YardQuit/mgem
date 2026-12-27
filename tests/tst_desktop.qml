// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Files/Desktop.js" as Desktop

TestCase {
    name: "Desktop"

    readonly property var places: ({ system: "file:///", home: "file:///home/me", trash: "trash:///" })

    function names(files, rows) {
        return Desktop.arrange(places, [], files.map(name => ({ name })), false, rows).map(item => item?.name ?? "-").join(" ");
    }

    function test_trash_is_at_the_foot() {
        compare(names([], 6), "System Home Programs - - Trash");
        compare(names(["a", "b", "c"], 6), "System Home Programs a b Trash c");
        compare(names(["a", "b", "c", "d"], 5), "System Home Programs a Trash b c d");
        compare(names(["a"], 1), "System Home Programs Trash a", "a very low screen");
    }

    function test_drives_come_before_files() {
        const found = Desktop.arrange(places, [{ name: "Stick" }], [{ name: "a" }], false, 5);
        compare(found.map(item => item.name).join(" "), "System Home Programs Stick Trash a");
    }

    function test_trash_shows_whether_it_is_full() {
        const icon = full => Desktop.arrange(places, [], [], full, 4).pop().icon;
        compare(icon(false), "user-trash");
        compare(icon(true), "user-trash-full");
    }
}
