// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Programs
import Mgem.Toolkit
import Mgem.Settings

TestCase {
    name: "Programs"

    readonly property var night: Look.theme("{}", true).values
    readonly property var day: Look.theme("{}", false).values

    function test_colours() {
        compare(Contrast.mix("#000000", "#ff8000", 0.5), "#804000");
        compare(Contrast.contrast("#ffffff", "#000000"), 21);
        verify(Contrast.isDark(night));
        verify(!Contrast.isDark(day));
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
        const found = Palette.terminal(row.colours);
        compare(found.length, 16);
        found.forEach((colour, i) => {
            verify(/^#[0-9a-f]{6}$/.test(colour), colour);
            if (i > 0)
                verify(Contrast.contrast(colour, row.colours.paper) >= 4.5, `${i}: ${colour}`);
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

    function test_kitty_with_a_font_of_its_own() {
        const values = Look.settings('{"font": "Some Sans", "terminalFont": "Some Mono", "terminalFontSize": 20}').values;
        const lines = Kitty.config(values, night, "/own").split("\n");
        verify(lines.includes('font_family family="Some Mono"'));
        verify(lines.includes("font_size 15"));
    }

    function test_gtk() {
        const values = Look.settings('{"corners": 4}').values;
        const light = Gtk.css(3, values, day), dark = Gtk.css(4, values, night);
        verify(light.includes("Adwaita/gtk-contained.css"));
        verify(dark.includes("Default/Default-dark.css"));
        verify(dark.includes(`@define-color theme_bg_color ${night.paper};`));
        for (const text of [light, dark]) {
            verify(/^button:active:not\(#mgem\), button:checked:not\(#mgem\) \{/m.test(text), "weighs more than GTK's own");
            verify(!/undefined|NaN|null/.test(text));
            compare(text.split("{").length, text.split("}").length);
        }
        // Menus are the paper in light mode, and a little apart from it in dark mode, where text on them stays readable.
        const menu = text => /(?:menu|popover)[^{}]*\{\s*background: (#[0-9a-f]{6});[^}]*border-radius/.exec(text)[1];
        compare(menu(light), day.paper);
        for (const accent of [night.accent, "#ffffff", "#ffe000", night.paper]) {
            const colours = Object.assign({}, night, { accent: accent }), found = menu(Gtk.css(4, values, colours));
            verify(Contrast.contrast(found, night.paper) > 1.1, accent + ": " + found);
            verify(Contrast.contrast(found, night.ink) > 7, accent + ": " + found);
        }
        verify(Gtk.nameFor(light) !== Gtk.nameFor(dark));
        verify(/^MGEM-[0-9a-f]{8}$/.test(Gtk.nameFor(light)), Gtk.nameFor(light));
    }

    function test_icons() {
        const start = Date.now(), files = Icons.files({ sheets: 2 }, night);
        const name = Gtk.nameFor(files.map(file => file.text).join(""));
        console.info(`${files.length} icons took ${Date.now() - start} ms`);
        const paths = files.map(file => file.path);
        compare(new Set(paths).size, paths.length);
        for (const wanted of ["16/folder.svg", "48/folder-open.svg", "96/application-pdf.svg", "24/steam.svg", "48/com.discordapp.Discord.svg"])
            verify(paths.includes(wanted), wanted);
        for (const file of files) {
            verify(/^[0-9]+\/[A-Za-z0-9+.-]+\.svg$/.test(file.path), file.path);
            verify(/^<svg .*<\/svg>$/.test(file.text), file.path);
            verify(!file.text.includes("undefined"), file.path);
        }
        verify(!paths.some(path => path.includes("symbolic")), "GTK would fill their lines");
        verify(Icons.index(night).includes("breeze-dark"));
        verify(!Icons.index(day).includes("breeze-dark"));
    }
}
