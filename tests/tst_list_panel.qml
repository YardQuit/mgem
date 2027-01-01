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

    PickList {
        id: picks
        width: 200
        height: 200
        visible: false
        items: ["alpha", "beta", "juliet"].map(name => ({ name: name, value: name }))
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

        // Puts these names in the list, with none selected, and gives it the keyboard.
        function fill(names: var): var {
            const list = findChild(panel, "list");
            panel.items = names.map(name => ({ name: name, value: name }));
            panel.takeFocus();
            tryCompare(list, "count", names.length);
            // The list settles later by itself, which would undo what is selected here.
            list.settle();
            list.currentIndex = 0;
            // A name begun by the test before this one has ended.
            tryCompare(list, "typed", "", 2000);
            return list;
        }

        function test_j_and_k_move_as_the_arrows_do() {
            const list = fill(["alpha", "beta", "kilo"]);
            keyClick(Qt.Key_J);
            compare(list.currentIndex, 1);
            keyClick(Qt.Key_J);
            keyClick(Qt.Key_J);
            compare(list.currentIndex, 2);
            keyClick(Qt.Key_K);
            compare(list.currentIndex, 1);
            keyClick(Qt.Key_J, Qt.ControlModifier);
            keyClick(Qt.Key_J, Qt.AltModifier);
            compare(list.currentIndex, 1);
        }

        function test_h_and_l_do_what_left_and_right_do() {
            fill(["alpha", "beta"]);
            panel.chosen = "alpha";
            panel.choiceLines = 1;
            panel.choices = ["one", "two", "three"];
            keyClick(Qt.Key_L);
            compare(panel.choice, 1);
            keyClick(Qt.Key_H);
            keyClick(Qt.Key_H);
            compare(panel.choice, 2);
            panel.choiceLines = 0;
            keyClick(Qt.Key_L);
            compare(panel.choice, 2);
            panel.choices = [];
            panel.chosen = "";
        }

        function test_shift_jumps_to_the_name_data() {
            return [{ tag: "h", key: Qt.Key_H, place: 1 }, { tag: "j", key: Qt.Key_J, place: 2 },
                { tag: "k", key: Qt.Key_K, place: 3 }, { tag: "l", key: Qt.Key_L, place: 4 }];
        }

        function test_shift_jumps_to_the_name(data) {
            const list = fill(["alpha", "hotel", "juliet", "kilo", "lima"]);
            keyClick(data.key, Qt.ShiftModifier);
            compare(list.currentIndex, data.place);
        }

        function test_a_name_that_is_begun_goes_on() {
            const list = fill(["alpha", "ocean", "ohio", "omega"]);
            keyClick(Qt.Key_O);
            keyClick(Qt.Key_H);
            compare(list.currentIndex, 2);
            keyClick(Qt.Key_J);
            compare([list.currentIndex, list.typed], [2, "ohj"]);
            // After a pause they are arrows again.
            tryCompare(list, "typed", "", 2000);
            keyClick(Qt.Key_J);
            compare(list.currentIndex, 3);
        }

        function test_only_latin_letters_are_arrows() {
            compare(ViKeys.arrow({ key: Qt.Key_J, text: "j", modifiers: Qt.NoModifier }), Qt.Key_Down);
            // The same keys in a Russian layout.
            for (const letter of ["р", "о", "л", "д"])
                compare(ViKeys.arrow({ key: 0, text: letter, modifiers: Qt.NoModifier }), 0, letter);
        }

        function test_the_box_to_search_with_takes_them_as_text() {
            panel.searchable = true;
            fill(["alpha", "beta"]);
            panel.find();
            for (const key of [Qt.Key_H, Qt.Key_J, Qt.Key_K, Qt.Key_L])
                keyClick(key);
            compare(panel.search, "hjkl");
            panel.search = "";
            panel.searchable = false;
        }

        function test_in_a_list_that_is_typed_in_to_find_they_are_letters() {
            picks.visible = true;
            picks.forceActiveFocus();
            tryCompare(picks, "count", 3);
            picks.currentIndex = 0;
            keyClick(Qt.Key_J);
            compare(picks.currentIndex, 2);
            picks.visible = false;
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
