// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit

TestCase {
    id: testCase
    name: "Icon"
    width: 200
    height: 200
    visible: true
    when: windowShown

    Component { id: maker; Icon { ratio: testCase.Screen.devicePixelRatio } }

    function shown(properties): var {
        const icon = createTemporaryObject(maker, testCase, properties);
        tryCompare(icon, "status", Image.Ready);
        return icon;
    }

    function markup(name, pixels, sheets, emblem): string {
        return Drawings.svg(name, pixels, sheets, emblem,
            { ink: "#000001", paper: "#000002", accent: "#000003", onaccent: "#000004" });
    }

    function test_every_drawing_loads() {
        verify(Drawings.names().length > 30);
        for (const name of Drawings.names())
            for (const sheets of [1, 2, 3])
                shown({ name: name, sheets: sheets }).destroy();
    }

    function test_no_colour_left_open() {
        for (const name of Drawings.names())
            for (const emblem of ["", "link", "lock"])
                verify(!/@|undefined|NaN/.test(markup(name, 48, 2, emblem)), name);
    }

    function test_unknown_names_data() {
        return [{ tag: "never drawn", name: "no-such-icon" }, { tag: "empty", name: "" },
                { tag: "a word JavaScript knows", name: "constructor" }];
    }

    function test_unknown_names(row) {
        verify(!Drawings.has(row.name));
        compare(markup(row.name, 48, 2, row.name), markup("unknown", 48, 2, ""));
        shown({ name: row.name });
    }

    function test_aliases() {
        for (const [alias, name] of Drawings.aliases) {
            verify(!Drawings.names().includes(alias), alias + " would never be shown");
            verify(Drawings.names().includes(name), name);
            compare(markup(alias, 48, 2, ""), markup(name, 48, 2, ""));
        }
        for (const name of ["system-users", "gliff"])
            verify(Drawings.has(name), name);
    }

    function test_every_drawing_is_another() {
        const drawn = Drawings.names().filter(name => !["application-x-cd-image", "media-optical"].includes(name));
        compare(new Set(drawn.map(name => markup(name, 48, 2, ""))).size, drawn.length);
    }

    // The square cuts off what goes beyond it.
    function test_nothing_is_cut_off() {
        for (const name of Drawings.names()) {
            const picture = grabImage(shown({ name: name, ink: "#000000", paper: "#000000", accent: "#000000" }));
            for (let at = 0; at < 48; at++)
                for (const [x, y] of [[at, 0], [at, 47], [0, at], [47, at]])
                    verify(picture.red(x, y) > 128, `${name} at ${x}, ${y}`);
        }
    }

    function test_sheets_change_documents_only() {
        verify(markup("application-pdf", 48, 1, "") !== markup("application-pdf", 48, 2, ""));
        verify(markup("application-pdf", 48, 2, "") !== markup("application-pdf", 48, 3, ""));
        compare(markup("folder", 48, 1, ""), markup("folder", 48, 3, ""));
    }

    function test_drawn_at_screen_size_data() {
        return [{ tag: "1", ratio: 1, pixels: 48 }, { tag: "1.25", ratio: 1.25, pixels: 60 },
                { tag: "1.5", ratio: 1.5, pixels: 72 }, { tag: "2", ratio: 2, pixels: 96 }];
    }

    function test_drawn_at_screen_size(row) {
        const icon = shown({ name: "folder", ratio: row.ratio });
        compare(icon.width, 48);
        compare(icon.implicitWidth, row.pixels);
    }

    function test_colours_and_sharp_edges() {
        const icon = shown({ name: "folder", ink: "#102030", paper: "#ffffff", accent: "#4fc36b" });
        const picture = grabImage(icon);
        // The left edge lies at 2.5 of 24, two pixels wide, with nothing half covered beside it.
        compare(picture.pixel(24, 30), "#4fc36b");
        const across = [];
        for (let x = 2; x < 9; x++)
            across.push(String(picture.pixel(x, 28)));
        compare(across.filter(colour => colour === "#102030").length, 2, across.join(" "));
        compare(across.filter(colour => colour === "#4fc36b").length, 3, across.join(" "));
    }
}
