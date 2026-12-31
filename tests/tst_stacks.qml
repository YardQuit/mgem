// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Hyprland/StackRules.js" as Stacks

TestCase {
    name: "Stacks"

    function test_places() {
        compare(Stacks.places("mgem-kept-stacks"), {});
        const found = Stacks.places("mgem-kept-stacks 2 4:100,-50,300,200 12");
        compare(Object.keys(found), ["2", "4", "12"]);
        compare(found["2"], null);
        compare(found["4"], Qt.rect(100, -50, 300, 200));
        compare(found["12"], null);
    }

    function test_what_is_none() {
        for (const text of ["", "mgem-kept-stacks x", "mgem-kept-stacks 2:1,2", "mgem-kept-stacks 2:1,2,-3,4"])
            compare(Stacks.places(text), {}, text);
    }
}
