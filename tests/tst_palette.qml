// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Settings
import Mgem.Text
import Mgem.Toolkit

TestCase {
    id: test
    name: "Palette"
    when: windowShown
    width: 400
    height: 500
    visible: true

    readonly property var hues: ["red", "orange", "yellow", "green", "cyan", "sky", "blue", "crystal", "purple",
        "violet", "brown", "grey"]

    ListPanel { id: panel; width: 400; height: 500; words: "Words."; empty: "Nothing." }

    function colours(theme, dark) {
        const request = new XMLHttpRequest();
        request.open("GET", Qt.resolvedUrl(`../themes/${theme}.json`), false);
        request.send();
        const found = Look.theme(request.responseText, dark);
        compare(found.problems, [], theme);
        compare(found.values.name.toLowerCase(), theme, "the file was read");
        return found.values;
    }

    function themes() {
        const rows = [];
        for (const theme of ["green", "night", "clay", "mono"])
            rows.push({ tag: theme + " light", theme: theme, dark: false },
                { tag: theme + " dark", theme: theme, dark: true });
        return rows;
    }

    // What a theme has been given out with stays.
    function test_green_data() {
        return [
            { tag: "light", dark: false, tones: {
                "": "#c5210f #a85f00 #946c00 #1f7a35 #0b7285 #0a7ab3 #0a66c2 #0a4fa8 #7d2ae8 #7533bd #906c48 #6a7282",
                "-middle": "#e29890 #d5b48a #ccba8a #97c0a1 #8ebdc5 #8ec0da #8eb7e1 #8eadd5 #c29cf2 #bea0df #cabaaa "
                    + "#b9bdc4",
                "-faint": "#f0d3d0 #ebdecd #e8e0cd #d3e3d7 #cfe2e5 #cfe3ed #cfdff0 #cfdbeb #e4d5f7 #e2d6ef #e7e0da "
                    + "#e0e2e4"
            }, terminal: "#000000 #c5210f #1f7a35 #946c00 #0a7ab3 #7d2ae8 #0a4fa8 #717171 #5d5d5d #c5210f #1f7a35 "
                + "#946c00 #0a7ab3 #7d2ae8 #0a4fa8 #717171" },
            { tag: "dark", dark: true, tones: {
                "": "#fa7970 #ff9000 #ffba00 #5fc97a #53c2c9 #45b1e8 #6eb0ff #99c7ff #d2a8ff #a870e8 #b8946e #838a97",
                "-middle": "#753e3e #77480c #775b0c #2f6242 #2a5e66 #235774 #36567e #49617e #63537e #503a74 #574a3d "
                    + "#3f4550",
                "-faint": "#342025 #342511 #342c11 #182f27 #162e35 #132b3b #1a2a3f #222e3f #2c293f #251f3b #282525 "
                    + "#1e242c"
            }, terminal: "#3d4046 #fa7970 #5fc97a #ffba00 #45b1e8 #d2a8ff #99c7ff #dadada #838a97 #fa7970 #5fc97a "
                + "#ffba00 #45b1e8 #d2a8ff #99c7ff #f4f4f4" }
        ];
    }

    function test_green(row) {
        const green = colours("green", row.dark), found = Palette.palette(green);
        for (const tone of Object.keys(row.tones))
            compare(hues.map(hue => found[hue + tone]).join(" "), row.tones[tone], tone);
        compare(Palette.terminal(green).join(" "), row.terminal);
    }

    function test_black_and_white_of_a_terminal_data() {
        return themes();
    }

    // Programs write with either of them on the other.
    function test_black_and_white_of_a_terminal(row) {
        const found = Palette.terminal(colours(row.theme, row.dark));
        for (const white of [7, 15])
            verify(Contrast.contrast(found[0], found[white]) >= 3, `${found[0]} and ${found[white]}`);
    }

    function test_every_accent_can_be_read_on_data() {
        return themes();
    }

    // Any colour can be picked: all of 216 that are spread evenly, and those the Control Panel offers.
    function test_every_accent_can_be_read_on(row) {
        const theme = colours(row.theme, row.dark), steps = ["00", "33", "66", "99", "cc", "ff"];
        const accents = ["#2f6bff", "#8e5cd9", "#d6336c", "#e8730c", "#f2b705"];
        for (const red of steps)
            for (const green of steps)
                for (const blue of steps)
                    accents.push(`#${red}${green}${blue}`);
        for (const accent of ["theme", ...accents]) {
            const found = Look.dressed(theme, Look.settings(JSON.stringify({ accentColour: accent })).values);
            verify(Contrast.contrast(found.accentInk, found.accent) >= 4.5, `${found.accentInk} on ${found.accent}`);
        }
    }

    function test_every_theme_can_be_read_data() {
        return themes();
    }

    function test_every_theme_can_be_read(row) {
        const theme = colours(row.theme, row.dark), found = Palette.palette(theme);
        compare(Object.keys(found), Palette.keys());
        const texts = hues.map(hue => [hue, found[hue]]).concat([["ink", theme.ink], ["dim", theme.dim]]);
        for (const [name, colour] of texts)
            verify(Contrast.contrast(colour, theme.paper) >= 4.5, `${name} ${colour}`);
    }

    // How far apart two colours look: the distance between them in OKLab, where about 0.02 is just seen.
    function apart(first, second) {
        const lab = colour => {
            const [r, g, b] = [1, 3, 5].map(at => parseInt(colour.slice(at, at + 2), 16) / 255)
                .map(value => value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4));
            const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
            const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
            const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
            return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s];
        };
        const a = lab(first), b = lab(second);
        return Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]);
    }

    function test_neighbours_can_be_told_apart_data() {
        return themes();
    }

    // Brown and grey are not on the circle of hues, and have no neighbours.
    function test_neighbours_can_be_told_apart(row) {
        const found = Palette.palette(colours(row.theme, row.dark));
        for (let i = 1; i < 10; i++) {
            const step = apart(found[hues[i - 1]], found[hues[i]]);
            verify(step >= 0.025, `${hues[i - 1]} and ${hues[i]}: ${step.toFixed(3)}`);
        }
    }

    function test_a_theme_turns_and_gives_colours() {
        const plain = Palette.palette(Look.theme("{}", false).values);
        const turned = Look.theme('{"turn": {"strength": 0.5, "pull": 0.3, "towards": 55}}', false).values;
        compare(turned.turn, { strength: 0.5, pull: 0.3, towards: 55 });
        verify(Palette.palette(turned).blue !== plain.blue);
        const given = Look.theme('{"light": {"red": "#123456", "blue-faint": "#eeeeff"}}', false).values;
        const found = Palette.palette(given);
        compare([found.red, found["blue-faint"], found.blue], ["#123456", "#eeeeff", plain.blue]);
        compare(found["red-faint"], Contrast.mix("#fafafa", "#123456", 0.18), "its tones follow it");
        compare(Palette.terminal(given)[1], "#123456");
    }

    function test_odd_values_in_a_theme_data() {
        return [
            { tag: "a name of a colour", text: '{"light": {"red": "red"}}' },
            { tag: "more than a colour", text: '{"light": {"red": "#123456;\\nshell x"}}' },
            { tag: "a number", text: '{"light": {"red-middle": 4}}' },
            { tag: "text for a turn", text: '{"turn": {"strength": "1"}}' },
            { tag: "a turn that is none", text: '{"turn": {"pull": null, "towards": []}}' }
        ];
    }

    function test_odd_values_in_a_theme(row) {
        const found = Look.theme(row.text, false);
        verify(found.problems.length > 0, "it is said");
        compare(Palette.palette(found.values), Palette.palette(Look.theme("{}", false).values));
    }

    function test_a_turn_beyond_its_limits() {
        const found = Look.theme('{"turn": {"strength": 99, "pull": -3, "towards": 900}}', false);
        compare(JSON.stringify(found.values.turn), JSON.stringify({ strength: 1.5, pull: 0, towards: 360 }));
        compare(found.problems.length, 3);
    }

    function test_code() {
        const theme = colours("clay", true), found = Palette.palette(theme);
        const written = JSON.parse(CodeTheme.file("MGEM dark", theme));
        compare(written.metadata.name, "MGEM dark");
        const colour = kind => written["text-styles"][kind]["text-color"];
        compare([colour("Keyword"), colour("String"), colour("Comment"), colour("Error"), colour("Normal")],
            [found.purple, found.green, found.grey, found.red, theme.ink]);
        compare(Object.keys(written["text-styles"]).length, 31, "every kind that the library has");
    }

    function test_words_that_say_what_went_wrong() {
        const words = findChild(panel, "words");
        verify(Qt.colorEqual(words.color, Theme.ink));
        panel.wrong = true;
        verify(Qt.colorEqual(words.color, Theme.error));
        verify(!Qt.colorEqual(Theme.error, Theme.ink));
        panel.wrong = false;
    }
}
