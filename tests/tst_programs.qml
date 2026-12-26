// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Programs
import Mgem.Settings

TestCase {
    name: "Programs"

    readonly property var night: Look.theme("{}", true).values
    readonly property var day: Look.theme("{}", false).values

    function test_colours() {
        compare(Colours.mix("#000000", "#ff8000", 0.5), "#804000");
        compare(Colours.contrast("#ffffff", "#000000"), 21);
        verify(Colours.isDark(night));
        verify(!Colours.isDark(day));
    }

    function test_terminal_colours_can_be_read_data() {
        const pale = Look.theme('{"light": {"paper": "#fbf3e4", "ink": "#2b1d16"}}', false).values;
        const middle = Look.theme('{"light": {"paper": "#9a9a9a", "ink": "#000000"}}', false).values;
        return [
            { tag: "light", colours: day }, { tag: "dark", colours: night },
            { tag: "pale", colours: pale }, { tag: "grey paper", colours: middle }
        ];
    }

    function test_terminal_colours_can_be_read(row) {
        const found = Colours.terminal(row.colours);
        compare(found.length, 16);
        found.forEach((colour, i) => {
            verify(/^#[0-9a-f]{6}$/.test(colour), colour);
            if (i > 0)
                verify(Colours.contrast(colour, row.colours.paper) >= 4.5, `${i}: ${colour}`);
        });
    }

    function test_kitty() {
        const values = Look.settings('{"font": "Some Mono", "fontSize": 16}').values;
        const lines = Kitty.config(values, night, "/home/kim/.config/kitty/kitty.conf").trim().split("\n");
        verify(lines.includes('font_family family="Some Mono"'));
        verify(lines.includes("font_size 12"));
        verify(lines.includes("background " + night.paper));
        compare(lines[lines.length - 1], "include /home/kim/.config/kitty/kitty.conf");
    }
}
