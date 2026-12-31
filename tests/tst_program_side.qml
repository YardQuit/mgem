// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Settings
import Mgem.Toolkit
import "../qml/Mgem/Launcher" as Inside

Item {
    id: scene
    width: 210
    height: 600

    readonly property var programs: [{ value: "a", category: "office" }, { value: "b", category: "games" }]
    readonly property var values: ({ collections: [{ name: "Work", programs: ["a", "gone"] }, { name: "Play\n", programs: [] }],
        programCategories: [] })

    Inside.ProgramSide {
        id: side
        anchors.fill: parent
        groups: ProgramGroups.groups(scene.values, scene.programs)
        collections: scene.values.collections
        programType: "application/x-mgem-programs"
        onPicked: key => chosen = key
    }

    // Something dragged, as the programs are.
    Item {
        id: dragged
        width: 1
        height: 1
        Drag.keys: ["application/x-mgem-programs"]
    }

    SignalSpy { id: picked; target: side; signalName: "picked" }
    SignalSpy { id: wanted; target: side; signalName: "newWanted" }
    SignalSpy { id: menus; target: side; signalName: "menuRequested" }
    SignalSpy { id: renames; target: side; signalName: "renameWanted" }
    SignalSpy { id: deletes; target: side; signalName: "deleteWanted" }
    SignalSpy { id: shifts; target: side; signalName: "shifted" }
    SignalSpy { id: leaves; target: side; signalName: "done" }
    SignalSpy { id: letters; target: side; signalName: "typed" }
    SignalSpy { id: drops; target: side; signalName: "dropped" }

    TestCase {
        name: "ProgramSide"
        when: windowShown

        function init() {
            side.chosen = "";
            side.cursor = "";
            side.collections = Qt.binding(() => scene.values.collections);
            for (const spy of [picked, wanted, menus, renames, deletes, shifts, leaves, letters, drops])
                spy.clear();
            side.forceActiveFocus();
        }

        function line(number: int): var {
            return findChild(side, "line" + number);
        }

        function test_what_is_listed() {
            compare(side.lines.map(one => one.heading ?? `${one.text}=${one.count ?? ""}`), ["All programs=2",
                "Collections", "Work=1", "Play\ufffd=0", "New collection...=", "Categories", "Office=1", "Games=1"]);
            compare(line(2).Accessible.name, "Work, 1 programs");
        }

        function test_the_arrows_choose_and_pass_over_headings() {
            keyClick(Qt.Key_Down);
            compare(side.chosen, "collection:Work");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Down);
            compare(side.cursor, "new", "the line for a new one is stopped at");
            compare(side.chosen, "collection:Play\n", "and shows nothing");
            keyClick(Qt.Key_Down);
            compare(side.chosen, "category:office");
            keyClick(Qt.Key_End);
            compare(side.chosen, "category:games");
            keyClick(Qt.Key_Down);
            compare(side.chosen, "category:games");
            keyClick(Qt.Key_Home);
            compare(side.chosen, "");
            keyClick(Qt.Key_Up);
            compare(side.chosen, "");
        }

        function test_return_makes_a_collection_or_leaves() {
            keyClick(Qt.Key_Return);
            compare(leaves.count, 1);
            compare(wanted.count, 0);
            side.cursor = "new";
            keyClick(Qt.Key_Return);
            compare(wanted.count, 1);
            compare(leaves.count, 1);
        }

        function test_the_keys_of_a_collection() {
            side.askMenu();
            compare(menus.count, 0, "all programs have no menu");
            keyClick(Qt.Key_F2);
            keyClick(Qt.Key_Delete, Qt.ControlModifier);
            keyClick(Qt.Key_Down, Qt.ControlModifier);
            compare(renames.count + deletes.count + shifts.count, 0, "all programs have none");
            compare(side.chosen, "");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_F2);
            keyClick(Qt.Key_Delete, Qt.ControlModifier);
            keyClick(Qt.Key_Delete);
            keyClick(Qt.Key_Delete, Qt.ControlModifier | Qt.AltModifier);
            keyClick(Qt.Key_Down, Qt.ControlModifier);
            keyClick(Qt.Key_Up, Qt.ControlModifier);
            side.askMenu();
            compare(renames.signalArguments[0][0], "Work");
            compare(deletes.count, 1, "Delete alone or with Alt too does nothing");
            compare(shifts.signalArguments.map(one => one[1]), [1, -1]);
            compare(menus.signalArguments[0][0], "Work");
        }

        function test_letters_are_for_the_search() {
            keyClick("a");
            keyClick("B", Qt.ShiftModifier);
            keyClick(Qt.Key_Space);
            keyClick("c", Qt.ControlModifier);
            keyClick(Qt.Key_Tab);
            compare(letters.signalArguments.map(one => one[0]), ["a", "B"]);
        }

        function test_a_drop_takes_the_programs_there_are() {
            verify(side.take(2, "a\nnone"));
            compare([drops.signalArguments[0][0], drops.signalArguments[0][1]], ["Work", ["a"]]);
            verify(!side.take(0, "a"), "all programs take none");
            verify(!side.take(-1, "a"));
            compare([drops.count, wanted.count], [1, 0]);
        }

        function test_a_clicked_line_has_the_keyboard() {
            waitForRendering(side);
            const marked = () => Array.from({ length: side.lines.length }, (_, n) => line(n))
                .filter(row => findChild(row, "keyboard").visible).length;
            scene.forceActiveFocus();
            compare(marked(), 0);
            mouseClick(line(2));
            verify(side.activeFocus);
            compare(marked(), 1, "one line says that the list has the keyboard");
            keyClick(Qt.Key_F2);
            compare(renames.count, 1);
        }

        function test_a_long_list_stays_put_and_shows_what_is_new() {
            const many = Array.from({ length: 30 }, (_, n) => ({ name: "c" + n, programs: [] }));
            const list = findChild(side, "list");
            side.collections = many;
            waitForRendering(side);
            list.contentY = 200;
            side.collections = many.slice();
            waitForRendering(side);
            compare(list.contentY, 200, "the lines that change do not move it");
            side.chosen = "collection:c29";
            side.cursor = "collection:c29";
            const row = line(side.at("collection:c29"));
            tryVerify(() => row.y >= list.contentY && row.y + row.height <= list.contentY + list.height);
        }

        function test_the_marked_line_follows_a_drag_that_scrolls() {
            side.collections = Array.from({ length: 40 }, (_, n) => ({ name: "c" + n, programs: [] }));
            waitForRendering(side);
            const list = findChild(side, "list"), drop = findChild(side, "drop");
            list.contentY = 0;
            dragged.x = 50;
            dragged.y = side.height - 10;
            dragged.Drag.active = true;
            dragged.y -= 1;
            tryVerify(() => list.contentY > 200);
            const under = line(drop.target);
            const at = list.contentY + dragged.y - list.y;
            verify(at >= under.y - 8 && at < under.y + under.height + 8, `${at} is not on the line at ${under.y}`);
            dragged.Drag.active = false;
        }

        function test_the_mouse() {
            waitForRendering(side);
            mouseClick(line(2));
            compare(side.chosen, "collection:Work");
            mouseClick(line(1));
            compare(picked.count, 1, "a heading is none to choose");
            mouseClick(line(2), 20, 10, Qt.RightButton);
            compare(menus.count, 1);
            mouseClick(line(6), 20, 10, Qt.RightButton);
            compare(menus.count, 1, "a category has no menu");
            mouseClick(line(4));
            compare(wanted.count, 1);
        }
    }
}
