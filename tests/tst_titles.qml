// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit
import "../frame/tests/patterns.js" as Patterns

Item {
    width: 500
    height: 200

    Frame { id: frame; width: 401; height: 101; title: "Home" }

    TestCase {
        name: "Titles"
        when: windowShown

        readonly property var scales: Patterns.scales
        // Below 1 there is no room for paper between the lines of some.
        readonly property var usualScales: scales.filter(scale => scale >= 1)

        function cleanup() {
            Theme.titleStyle = "lines";
            Theme.tiledTitleStyle = "ink";
            frame.form = Frame.Full;
            frame.focused = true;
            frame.ratio = 1;
        }

        // The distances between the numbers, without those that are there twice.
        function distances(numbers) {
            const sorted = [...new Set(numbers)].sort((a, b) => a - b);
            return [...new Set(sorted.slice(1).map((number, index) => number - sorted[index]))];
        }

        // How far down the lines of a style are.
        function rows(style, scale) { return Titles.pattern(style, scale).lines.map(line => line.y); }

        function test_whole_pixels_in_the_title() {
            for (const style of Titles.names()) {
                for (const scale of scales) {
                    const pattern = Titles.pattern(style, scale), tag = `${style} at ${scale}`;
                    const boxes = pattern.lines.concat(pattern.tile?.boxes ?? []);
                    for (const box of boxes) {
                        for (const number of Object.values(box))
                            compare(number, Math.round(number), tag);
                        verify(box.y >= 0 && box.height > 0, tag);
                        verify(box.y + box.height <= pattern.height, tag + " is too high");
                    }
                }
            }
        }

        function test_even_distances() {
            for (const scale of usualScales) {
                for (const style of ["fine", "bricks"])
                    compare(distances(rows(style, scale)).length, 1, style + " at " + scale);
                const dots = Titles.pattern("dots", scale).tile, places = dots.boxes.map(box => box.x);
                compare(distances(dots.boxes.map(box => box.y)).length, 1, "dots at " + scale);
                compare(distances(places.concat(dots.width)).length, 1, "dots to the side at " + scale);
                const thickness = Math.max(1, Math.floor(scale)), fine = Titles.pattern("fine", scale).lines;
                verify(fine[1].y - fine[0].y > thickness, "there is paper between fine lines at " + scale);
            }
            for (const scale of [1, 1.25, 1.5, 2])
                compare(distances(rows("lines", scale)).length, 1, "lines at " + scale);
        }

        // A sum of all that is seen of a pattern, as frame/tests/titles.cpp makes it.
        function sumOf(pattern) {
            const width = pattern.tile?.width ?? 1, seen = new Array(width * pattern.height).fill(".");
            const lines = pattern.lines.map(line => ({ x: 0, y: line.y, width: width, height: line.height }));
            for (const box of (pattern.tile?.boxes ?? []).concat(lines))
                for (let y = box.y; y < box.y + box.height; y++)
                    for (let x = box.x; x < box.x + box.width; x++)
                        seen[y * width + x % width] = "#";
            let sum = 2166136261;
            for (const letter of width + " " + seen.join(""))
                sum = Math.imul(sum ^ letter.charCodeAt(0), 16777619) >>> 0;
            return sum;
        }

        // The same sums are compared with the pixels of mgem-frame there.
        function test_the_plugin_has_the_same_pixels() {
            const colours = { accent: "#112233", accentInk: "#445566", frame: "#778899" }, right = {};
            for (const style of Titles.names())
                right[Titles.described(style, colours)] = scales.map(scale => sumOf(Titles.pattern(style, scale)));
            if (JSON.stringify(right) !== JSON.stringify(Patterns.sums))
                console.info("The sums for frame/tests/patterns.js are now:\n" + Object.entries(right)
                    .map(([text, sums]) => `    "${text}": [${sums.join(", ")}],`).join("\n"));
            compare(Patterns.sums, right);
        }

        // As they were drawn before there were styles.
        function test_the_usual_lines() {
            for (const scale of scales)
                compare(rows("lines", scale), [0, 4, 8, 12].map(y => Math.round(y * scale)), "at " + scale);
        }

        function test_a_tile_as_a_picture() {
            const pattern = { height: 2, lines: [], tile: { width: 3, boxes: [{ x: 2, y: 1, width: 2, height: 1 }] } };
            compare(Titles.picture(pattern, "#0a0B0c", "#ffffff"), "P3 3 2 255 "
                + "255 255 255 255 255 255 255 255 255 10 11 12 255 255 255 10 11 12\n");
        }

        function test_colours_for_the_plugin() {
            const colours = { accent: "#112233", accentInk: "#445566", frame: "#778899" };
            verify(Titles.described("accent", colours).startsWith("112233 445566 ink:"));
            verify(Titles.described("coloured", colours).startsWith("paper ink 778899: line 0 0,"));
            for (const style of Titles.names())
                verify(/^((paper|ink|[0-9a-f]{6}) ?){3}:/.test(Titles.described(style, colours)), style);
        }

        function test_a_faint_accent_has_lines() {
            const colours = { accent: "#fff3a0", accentInk: "#000000", frame: "#778899", accentFaint: true };
            compare(Titles.described("accent", colours), "fff3a0 000000 ink: line 0 0, line 12 0");
            compare(Titles.described("plain", colours), "paper ink ink:");
            compare(Titles.pattern("accent", 1, true).lines.map(line => line.y), [0, 12]);
            compare(Titles.pattern("accent", 1, false).lines, []);
            compare(Titles.pattern("plain", 1, true).lines, []);
            Theme.titleStyle = "accent";
            Theme.accentFaint = true;
            compare(band().pattern.lines.length, 2);
            Theme.accentFaint = false;
            compare(band().pattern.lines.length, 0);
        }

        function band() { return findChild(frame, "titleText").parent.parent; }

        function test_which_title_has_which_style() {
            Theme.titleStyle = "dots";
            Theme.tiledTitleStyle = "bars";
            for (const [form, style] of [["Full", "dots"], ["Accessory", "dots"], ["Slim", "bars"], ["Thin", "bars"]]) {
                frame.form = Frame[form];
                compare(band().style, style, form);
            }
        }

        function test_colours_of_a_filled_title() {
            Theme.titleStyle = "accent";
            verify(Qt.colorEqual(band().back, Theme.accent));
            for (const name of ["closeBox", "fullBox"])
                verify(Qt.colorEqual(findChild(frame, name).ink, Theme.accentInk), name);
            verify(Qt.colorEqual(findChild(frame, "titleText").color, Theme.accentInk));
            frame.focused = false;
            verify(Qt.colorEqual(band().back, Theme.paper), "a window that is not in use has none");
            verify(Qt.colorEqual(findChild(frame, "fullBox").ink, Theme.ink));
            verify(Qt.colorEqual(findChild(frame, "titleText").color, Theme.dim));
        }

        function test_a_repeated_pattern_is_there_only_in_use() {
            const tile = findChild(frame, "tile");
            verify(!tile.visible, "lines need none");
            Theme.titleStyle = "crossed";
            for (const scale of [1, 1.25, 1.5, 2]) {
                frame.ratio = scale;
                tryCompare(tile, "status", Image.Ready);
                const width = Titles.pattern("crossed", scale).tile.width;
                compare(tile.implicitWidth, width, "a pixel is a pixel at " + scale);
                compare(tile.width, Math.round(band().width * scale));
            }
            frame.focused = false;
            verify(!tile.visible);
        }

        function test_a_pattern_is_there_as_soon_as_the_window_is_in_use() {
            frame.focused = false;
            Theme.titleStyle = "slanted";
            frame.ratio = 1.75;
            const tile = findChild(frame, "tile");
            tryCompare(tile, "status", Image.Ready, 1000, "it is loaded before");
            frame.focused = true;
            compare(tile.status, Image.Ready);
            verify(tile.visible);
        }
    }
}
