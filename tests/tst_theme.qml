// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Settings
import Mgem.Toolkit

TestCase {
    name: "Theme"

    readonly property var named: ["paper", "ink", "accent", "accentInk", "accentFaint", "dim", "frame"]

    function test_all_colours_are_put_on_data() {
        const own = ['{}', '{"accentColour": "#fafafa"}', '{"accentColour": "#f2b705"}'], rows = [];
        for (const text of ['{}', '{"light": {"paper": "#eeeeee", "ink": "#101010", "orange": "#123456", "red": "#a00000"}}'])
            for (const dark of [false, true])
                for (const settings of own)
                    rows.push({ tag: `${text} ${dark} ${settings}`, theme: text, dark: dark, settings: settings });
        return rows;
    }
    function test_all_colours_are_put_on(row) {
        const colours = Look.dressed(Look.theme(row.theme, row.dark).values, Look.settings(row.settings).values);
        colours.frame = "#abcdef";
        // Something else before, so that one that is left out is seen.
        for (const name of named.concat("error", "warning"))
            Theme[name] = name === "accentFaint" ? !colours.accentFaint : "#010203";
        Theme.wear(colours);
        for (const name of named)
            compare(String(Theme[name]), String(colours[name]), name);
        compare(String(Theme.error), Palette.palette(colours).red);
        compare(String(Theme.warning), Palette.palette(colours).orange);
    }
}
