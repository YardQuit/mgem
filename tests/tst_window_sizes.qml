// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Settings

TestCase {
    name: "WindowSizes"

    function test_what_is_typed_data() {
        return [
            { tag: "a number", text: "1920", pixels: 1920 },
            { tag: "with spaces", text: " 720 ", pixels: 720 },
            { tag: "the least", text: "100", pixels: 100 },
            { tag: "the most", text: "8192", pixels: 8192 },
            { tag: "too small", text: "99", pixels: null },
            { tag: "too large", text: "8193", pixels: null },
            { tag: "very large", text: "99999999999999999999", pixels: null },
            { tag: "nothing", text: "", pixels: null },
            { tag: "a part", text: "1920.5", pixels: null },
            { tag: "less than nothing", text: "-1920", pixels: null },
            { tag: "another notation", text: "0x780", pixels: null },
            { tag: "with a power", text: "1e3", pixels: null },
            { tag: "words", text: "1920); os.exit(", pixels: null }
        ];
    }

    function test_what_is_typed(row) {
        compare(WindowSizes.pixels(row.text), row.pixels);
    }

    function test_a_size() {
        compare(WindowSizes.parsed("1920x1080"), [1920, 1080]);
        for (const text of ["1920", "1920x", "x1080", "1920x1080x3", "1920X1080", "50x1080", "", "x"])
            compare(WindowSizes.parsed(text), null, text);
        verify(WindowSizes.isSize("1000x700"));
        for (const text of ["01000x700", "1000 x 700", "1000x70", "wide"])
            verify(!WindowSizes.isSize(text), text);
    }

    function test_the_usual_ones_can_be_read() {
        for (const name of WindowSizes.usual)
            verify(WindowSizes.isSize(name), name);
    }

    function test_own_sizes_are_kept() {
        let values = Look.settings("{}").values;
        const keep = (width, height, framed) => values = Object.assign({}, values, WindowSizes.kept(values, [width, height], framed));
        keep(1920, 1080, true);
        compare(values.windowSizes, [], "a usual one is there already");
        compare(values.sizeFramed, true);
        for (let width = 1; width <= WindowSizes.most + 1; width++)
            keep(width * 200, 500, false);
        compare(values.windowSizes.length, WindowSizes.most);
        compare(values.windowSizes[0].name, "400x500", "the oldest goes");
        keep(400, 500, false);
        compare(values.windowSizes[WindowSizes.most - 1].name, "400x500", "one that is used again is the newest");
        compare(values.windowSizes.length, WindowSizes.most);
        compare(Look.settings(JSON.stringify(values)).problems, []);
        compare(WindowSizes.all(values).length, WindowSizes.usual.length + WindowSizes.most);
    }

    function test_the_file_is_checked() {
        const found = Look.settings('{"windowSizes": [{"name": "1000x700"}, {"name": "10x10"}, {"name": "1x1); x("}, 3], "sizeFramed": "yes"}');
        compare(found.values.windowSizes, [{ name: "1000x700" }]);
        compare(found.values.sizeFramed, false);
    }
}
