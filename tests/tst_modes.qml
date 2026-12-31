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

    function test_what_takes_the_plugin() {
        verify(!Modes.can('{"1": "desktop", "widths": false}', "widths"));
        verify(Modes.can('{"1": "desktop", "rows": false}', "widths"));
        verify(!Modes.can('{"1": "desktop", "rows": false}', "rows"));
        verify(!Modes.can('{"widths": true, "depth": false}', "depth"));
        for (const text of ['{"widths": true}', '{"1": "grid"}', "", "{", "null"])
            verify(Modes.can(text, "widths"), text);
        compare(Modes.read('{"3": "grid", "widths": false}'), { "3": "grid" });
    }

    function test_clean() {
        const values = { stripTitles: false, gridTitles: true };
        verify(Modes.isClean("strip", values));
        verify(!Modes.isClean("grid", values));
        verify(!Modes.isClean("desktop", values));
    }

    function test_floated() {
        verify(Modes.isFloated({ tags: ["mgem-share_1_2", "mgem-floated"] }));
        for (const window of [undefined, null, {}, { tags: [] }, { tags: ["mgem-small"] }])
            verify(!Modes.isFloated(window), JSON.stringify(window));
    }

    function test_aside() {
        for (const window of [{ tags: ["mgem-small"] }, { tags: ["mgem-small*"] }, { tags: ["mgem-size_300_200"] },
            { pinned: true, tags: [] }])
            verify(Modes.isAside(window), JSON.stringify(window));
        for (const window of [undefined, {}, { tags: [] }, { tags: ["mgem-floated", "mgem-smaller"], pinned: false }])
            verify(!Modes.isAside(window), JSON.stringify(window));
    }

    function test_full_screen() {
        compare(Modes.fullScreen({ fullscreen: 2, fullscreenClient: 2 }), "whole");
        compare(Modes.fullScreen({ fullscreen: 2, fullscreenClient: 0 }), "whole");
        compare(Modes.fullScreen({ fullscreen: 0, fullscreenClient: 2 }), "within");
        compare(Modes.fullScreen({ fullscreen: 1, fullscreenClient: 2 }), "within");
        for (const window of [undefined, {}, { fullscreen: 0, fullscreenClient: 0 }, { fullscreen: 1, fullscreenClient: 1 }])
            compare(Modes.fullScreen(window), "", JSON.stringify(window));
    }

    function test_corners() {
        compare(Modes.corner("grid", { gap: 0, corners: 9 }), 0);
        compare(Modes.corner("grid", { gap: 1, corners: 9 }), 9);
        compare(Modes.corner("desktop", { gap: 0, corners: 9 }), 9);
    }
}
