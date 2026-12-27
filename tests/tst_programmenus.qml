// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Menus/MenuRules.js" as Rules

TestCase {
    name: "ProgramMenus"

    function item(text: string, other: var): var {
        return Object.assign({ text: text, keys: "", checked: false, enabled: true, present: true, line: false,
            heading: false }, other);
    }
    readonly property var menus: [
        { title: "File", role: "", items: [item("New"), item("", { line: true }), item("Save", { enabled: false })] },
        { title: "View", role: "view", items: [item("Wrap", { checked: true }), item("Gone", { present: false })] }
    ]

    function test_what_is_told_is_read() {
        const line = Rules.told("Text", true, menus);
        compare(line.indexOf("\n"), line.length - 1, "one line each time");
        compare(Rules.read(line), { name: "Text", active: true, menus: menus });
    }

    function test_texts_stay_on_their_line() {
        const read = Rules.read(Rules.told("a\u2028b", true, [{ title: "A title that is much too long for the bar",
            role: "", items: [item("x\u202ey\u200bz"), item("\u00e9\u20ac")] }]));
        compare(read.name, "a\ufffdb");
        compare(read.menus[0].title, "A title that is much");
        compare(read.menus[0].items[0].text, "x\ufffdy\ufffdz");
        compare(read.menus[0].items[1].text, "\u00e9\u20ac");
    }

    function test_a_line_can_be_read_in_pieces() {
        verify(/^[\x00-\x7f]*$/.test(Rules.told("\u00e9", true, [{ title: "\u20ac", role: "", items: [] }])));
    }

    function test_nonsense_is_not_read() {
        for (const line of ["", "{", "3", "null", "[]", '{"name": "", "menus": []}', '{"name": "x", "menus": 3}'])
            compare(Rules.read(line), null, line);
        const odd = Rules.read('{"name": "a\\nb", "active": 1, "menus": [null, {"title": 4, '
            + '"items": [null, {"text": {}, "enabled": "yes"}]}]}');
        compare(odd.name, "a\ufffdb");
        compare(odd.active, false);
        compare(odd.menus[1].items[1], item("", { enabled: false, present: false }));
        const full = { title: "", role: "", items: Array(200).fill(item("")) };
        const many = Rules.read(Rules.told("x".repeat(500), false, Array(30).fill(full)));
        compare([many.name.length, many.menus.length, many.menus[0].items.length], [20, 8, 60]);
    }

    function test_chosen() {
        compare(Rules.chosen(Rules.choice(0, 0, "New"), menus).text, "New");
        compare(Rules.chosen(Rules.about(), menus), "about");
        compare(Rules.chosen(Rules.choice(0, 0, "Close"), menus), null, "another one than was seen");
        for (const [menu, place, text] of [[0, 2, "Save"], [0, 1, ""], [1, 1, "Gone"], [4, 0, "New"], [0, 9, "New"],
                ["length", 0, "New"]])
            compare(Rules.chosen(Rules.choice(menu, place, text), menus), null, text);
        compare(Rules.chosen("{", menus), null);
    }
}
