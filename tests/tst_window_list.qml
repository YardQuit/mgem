// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Hyprland/WindowRules.js" as Rules

TestCase {
    name: "WindowList"

    function test_address() {
        verify(Rules.isAddress("5600349aeb20"));
        for (const text of ["", "0x5600349aeb20", "56 00", "5600\") os.exit(", "ABC", "11112222333344445"])
            verify(!Rules.isAddress(text), text);
    }

    function test_names() {
        compare(Rules.nameOf("Home/", "mgem-files"), "Home/");
        compare(Rules.nameOf("", "kitty"), "kitty", "without a title it has the name of its program");
        compare(Rules.nameOf(" \t", "kitty"), "kitty");
        compare(Rules.nameOf("", ""), "");
        compare(Rules.nameOf(undefined, null), "");
        compare(Rules.nameOf("<b>bold</b> &amp;", ""), "<b>bold</b> &amp;", "markup stays what it is");
        compare(Rules.nameOf("a\u202egnp.exe\nb", ""), "a\ufffdgnp.exe\ufffdb", "what turns the text round is a mark");
        compare(Rules.nameOf("x".repeat(100000), "").length, 300);
    }

    function test_order() {
        const windows = ["a", "b", "c", "d"].map(address => ({ address: address }));
        const order = text => Rules.ordered(windows, text).map(one => one.address).join("");
        compare(order("c a"), "cabd", "those that nothing is said of come last, as they were");
        compare(order("e d c b a"), "dcba", "one that is gone is left out");
        compare(order(""), "abcd");
    }

    function test_workspaces() {
        const windows = ["10", "2", "mail", "2", "", "1", Rules.HIDDEN, "special:notes"].map((workspace, place) =>
            ({ workspace: workspace, address: String(place) }));
        compare(Rules.byWorkspace(windows).map(group => group.workspace), ["1", "2", "10", "", "mail", "special:notes",
            Rules.HIDDEN]);
        compare(Rules.byWorkspace(windows)[1].windows.map(one => one.address), ["1", "3"]);
        compare(Rules.byWorkspace([]), []);
    }
}
