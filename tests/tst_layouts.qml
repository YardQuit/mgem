// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Hyprland/Layouts.js" as Rules

TestCase {
    name: "Layouts"

    function text(keyboards, last) {
        return Rules.inUse(JSON.stringify({ keyboards: keyboards }), last ?? "")?.text ?? "";
    }

    function keyboard(name, layout, index, main) {
        return { name: name, layout: layout, active_layout_index: index, main: !!main };
    }

    function test_one_layout_is_not_shown() {
        compare(text([keyboard("a", "us", 0, true)]), "");
        compare(text([]), "");
    }

    function test_text() {
        compare([0, 1, 2].map(index => text([keyboard("a", "us,us,se", index, true)])), ["US", "US2", "SE"]);
        compare(text([keyboard("a", "us,se", 7, true)]), "");
    }

    function test_the_keyboard_that_counts() {
        const keyboards = [keyboard("buttons", "us", 0, true), keyboard("a", "us,se", 0), keyboard("b", "us,se", 1)];
        compare(text(keyboards), "US");
        compare(text(keyboards, "b"), "SE", "the one that was switched last");
        compare(text(keyboards, "buttons"), "US", "but not one with a single layout");
    }

    function test_odd_answers() {
        for (const answer of ["", "{", "null", "{}", '{"keyboards": [null, {}]}'])
            compare(Rules.inUse(answer, ""), null, answer);
        compare(Rules.keyboardOf("a-keyboard,English (US, intl.)"), "a-keyboard");
    }
}
