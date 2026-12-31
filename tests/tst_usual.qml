// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Control

Item {
    id: scene
    width: 700
    height: 500

    UsualPanel { id: panel; width: implicitWidth; height: implicitHeight }

    SignalSpy { id: asks; target: panel; signalName: "asked" }
    SignalSpy { id: undos; target: panel; signalName: "undoAsked" }
    SignalSpy { id: faults; target: panel; signalName: "faultAsked" }
    SignalSpy { id: ends; target: panel; signalName: "finished" }

    TestCase {
        name: "Usual"
        when: windowShown

        // As "mgem reset --list --json" prints it.
        function known(own: var, undo: var): var {
            return { parts: ["look", "windows", "depth", "shortcuts", "screens", "bar", "keyboard", "all"]
                .map(name => ({ name: name, own: own.includes(name), problem: "" })), undo: undo };
        }

        function press(name: string) {
            const button = findChild(panel, name);
            verify(button && button.visible, name);
            mouseClick(button);
        }

        function init() {
            panel.failed = false;
            panel.busy = false;
            panel.chosen = [];
            panel.note = "";
            panel.trouble = false;
            panel.known = known(["look", "bar", "all"], null);
            for (const spy of [asks, undos, faults, ends])
                spy.clear();
            const top = name => findChild(panel, name).mapToItem(panel, 0, 0).y;
            tryVerify(() => top("part-all") > top("part-look"), 5000, "the lines have their places");
        }

        function test_parts_are_chosen() {
            const put = findChild(panel, "put");
            verify(!put.enabled, "nothing is chosen yet");
            press("put");
            compare(asks.count, 0);
            press("part-screens");
            compare(panel.chosen, [], "it is as usual already");
            press("part-look");
            press("part-bar");
            press("put");
            compare(asks.signalArguments[0][0], ["look", "bar"]);
            press("part-look");
            compare(panel.chosen, ["bar"]);
            press("part-all");
            compare(panel.chosen, ["all"]);
            verify(findChild(panel, "part-screens").checked, "it has all the others");
            press("part-bar");
            compare(panel.chosen, []);
        }

        function test_nothing_while_it_works() {
            panel.known = known(["all"], { doing: "reset", when: "", parts: [] });
            panel.chosen = ["all"];
            panel.busy = true;
            press("put");
            press("undo");
            press("part-all");
            compare([asks.count, undos.count, panel.chosen], [0, 0, ["all"]]);
        }

        function test_before_it_is_known() {
            panel.known = null;
            press("part-all");
            compare(panel.chosen, []);
            verify(!findChild(panel, "undo").visible);
        }

        function test_taking_it_back() {
            verify(!findChild(panel, "undo").visible);
            panel.known = known([], { doing: "reset", when: "2026-12-31 14:05", parts: ["look", "bar"] });
            const note = findChild(panel, "note");
            verify(note.text.includes("2026-12-31 14:05") && note.text.includes("Look, Menu bar"), note.text);
            press("undo");
            compare(undos.count, 1);
            panel.known = known(["look"], { doing: "undo", when: "2026-12-31 14:05", parts: ["look"], cut: true });
            verify(note.text.includes("cut off"), note.text);
            compare(findChild(panel, "undo").text, "Put that right");
            panel.note = "The disk is full.";
            compare(note.text, "The disk is full.", "what went wrong comes first");
        }

        function test_a_part_that_cannot() {
            const found = known(["look"], null);
            found.parts[0].problem = "it is a link";
            panel.known = found;
            press("part-look");
            compare(panel.chosen, []);
        }

        function test_after_a_fault() {
            panel.failed = true;
            verify(findChild(panel, "says").text.includes("fault"));
            verify(!findChild(panel, "part-look"));
            press("fault");
            compare(faults.count, 1);
            press("close");
            compare(ends.count, 1);
            press("put");
            compare(asks.count, 0, "it asks what first");
            verify(findChild(panel, "part-look").visible);
        }

        // As on a small screen, or one with a scale that is too large.
        function test_with_little_room() {
            const whole = panel.implicitHeight;
            panel.height = 250;
            const put = findChild(panel, "put"), all = findChild(panel, "part-all"), scroll = findChild(panel, "scroll");
            verify(put.mapToItem(panel, 0, put.height).y <= 250, "the buttons are in sight");
            verify(scroll.y + scroll.height <= put.mapToItem(panel, 0, 0).y, "and the parts are not under them");
            verify(all.mapToItem(panel, 0, 0).y > 250);
            all.forceActiveFocus();
            tryVerify(() => all.mapToItem(scroll, 0, all.height).y <= scroll.height);
            keyClick(Qt.Key_Space);
            compare(panel.chosen, ["all"]);
            compare(panel.implicitHeight, whole, "it asks for as much room as before");
            panel.height = Qt.binding(() => panel.implicitHeight);
            compare(scroll.height, scroll.contentHeight);
        }

        function test_with_the_keyboard() {
            findChild(panel, "part-look").forceActiveFocus();
            keyClick(Qt.Key_Space);
            compare(panel.chosen, ["look"]);
            findChild(panel, "put").forceActiveFocus();
            keyClick(Qt.Key_Return);
            compare(asks.count, 1);
        }
    }
}
