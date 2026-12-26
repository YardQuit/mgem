// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Hyprland/Modes.js" as Modes

TestCase {
    name: "Modes"

    function test_file() {
        compare(Modes.read('{"1": "desktop", "2": "strip", "9": "grid"}'), { "1": "desktop", "2": "strip", "9": "grid" });
        compare(Modes.read('{"1": "tabs", "2": 3, "3": "grid"}'), { "3": "grid" });
        for (const text of ["", "{", "null", "3"])
            compare(Modes.read(text), {}, text);
    }

    function test_clean() {
        const values = { stripTitles: false, gridTitles: true };
        verify(Modes.isClean("strip", values));
        verify(!Modes.isClean("grid", values));
        verify(!Modes.isClean("desktop", values));
    }

    function test_corners() {
        compare(Modes.corner("grid", { gap: 0, corners: 9 }), 0);
        compare(Modes.corner("grid", { gap: 1, corners: 9 }), 9);
        compare(Modes.corner("desktop", { gap: 0, corners: 9 }), 9);
    }
}
