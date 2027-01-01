// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit

Item {
    width: 400
    height: 300

    ListPanel {
        id: panel
        anchors.fill: parent
    }

    StepPanel {
        id: step
        anchors.fill: parent
        visible: false
    }

    property int closed: 0

    SignalSpy { id: acts; target: panel; signalName: "acted" }

    TestCase {
        name: "ListPanel"
        when: windowShown

        function init() {
            acts.clear();
            closed = 0;
            panel.closing = null;
            panel.actions = [];
        }

        // The names on the buttons at the foot, from left to right.
        function row(of: var): var {
            const found = [];
            const look = item => {
                if (item.objectName === "close" || item.objectName.startsWith("act-"))
                    found.push(item);
                Array.from(item.children).forEach(look);
            };
            look(of);
            return found.sort((a, b) => a.y - b.y || a.x - b.x);
        }

        function test_no_button_that_closes_where_there_is_nothing_to_close() {
            panel.actions = [{ id: "go", name: "Go on" }];
            compare(row(panel).map(button => button.text), ["Go on"]);
        }

        function test_close_is_the_last_of_the_buttons_data() {
            return [{ tag: "a list", of: panel }, { tag: "a step", of: step }];
        }

        function test_close_is_the_last_of_the_buttons(data) {
            data.of.visible = true;
            data.of.closing = () => closed++;
            compare(row(data.of).map(button => button.text), ["Close"]);
            // One of the window's own may have that for its id.
            data.of.actions = [{ id: "close", name: "Close to others" }, { id: "go", name: "Go on", primary: true }];
            tryVerify(() => row(data.of)[1]?.x > 0);
            compare(row(data.of).map(button => button.text), ["Close to others", "Go on", "Close"]);
            const button = row(data.of)[2];
            mouseClick(button);
            compare(closed, 1);
            button.forceActiveFocus();
            keyClick(Qt.Key_Return);
            compare(closed, 2);
            data.of.visible = data.of === panel;
            data.of.closing = null;
            data.of.actions = [];
        }

        function test_close_stays_in_the_corner_where_the_buttons_need_two_lines() {
            panel.closing = () => closed++;
            // How far from the right and the bottom of the foot the button ends.
            const corner = () => {
                const button = row(panel).find(item => item.objectName === "close"), foot = button.parent.parent;
                const end = button.mapToItem(foot, button.width, button.height);
                return [Math.round(foot.width - end.x), Math.round(foot.height - end.y)];
            };
            tryCompare(panel, "height", 300);
            // A pixel of rounding is left at the right.
            const there = () => corner()[0] >= 21 && corner()[0] <= 22 && corner()[1] === 16;
            tryVerify(there, 1000, "in the corner alone");
            panel.actions = [1, 2, 3].map(n => ({ id: "n" + n, name: "A rather long name " + n }));
            tryVerify(() => row(panel).length === 4 && row(panel)[3].y > row(panel)[0].y);
            tryVerify(there, 1000, "in the corner still");
            mouseClick(row(panel).find(item => item.objectName === "close"));
            compare(closed, 1);
        }

        function test_left_and_right_mark_a_choice() {
            const list = findChild(panel, "list");
            panel.items = [{ name: "alpha", value: "alpha" }];
            panel.takeFocus();
            tryCompare(list, "count", 1);
            list.settle();
            list.currentIndex = 0;
            panel.chosen = "alpha";
            panel.choiceLines = 1;
            panel.choices = ["one", "two", "three"];
            keyClick(Qt.Key_Right);
            compare(panel.choice, 1);
            keyClick(Qt.Key_Left);
            keyClick(Qt.Key_Left);
            compare(panel.choice, 2);
            // Fewer choices keep the mark on one of them.
            panel.choices = ["one"];
            compare(panel.choice, 0);
            panel.choices = [];
            panel.choiceLines = 0;
            panel.chosen = "";
        }

        function test_return_does_not_close() {
            panel.closing = () => closed++;
            panel.answer();
            panel.actions = [{ id: "go", name: "Go on", primary: true, off: true }];
            panel.answer();
            panel.takeFocus();
            keyClick(Qt.Key_Return);
            compare(closed, 0);
            compare(acts.count, 0);
        }

        function test_answer_presses_the_primary_button() {
            panel.actions = [{ id: "cancel", name: "Cancel" }, { id: "go", name: "Go on", primary: true }];
            panel.answer();
            compare(acts.count, 1);
            compare(acts.signalArguments[0][0], "go");
        }

        function test_but_not_one_that_is_off_or_held() {
            panel.actions = [{ id: "go", name: "Go on", primary: true, off: true }];
            panel.answer();
            panel.actions = [{ id: "go", name: "Go on", primary: true }];
            panel.hold();
            panel.answer();
            compare(acts.count, 0);
            tryVerify(() => { panel.answer(); return acts.count > 0; }, 2000);
        }
    }
}
