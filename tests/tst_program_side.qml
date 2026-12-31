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

    SignalSpy { id: picked; target: side; signalName: "picked" }
    SignalSpy { id: wanted; target: side; signalName: "newWanted" }
    SignalSpy { id: menus; target: side; signalName: "menuRequested" }
    SignalSpy { id: renames; target: side; signalName: "renameWanted" }
    SignalSpy { id: deletes; target: side; signalName: "deleteWanted" }
    SignalSpy { id: shifts; target: side; signalName: "shifted" }
    SignalSpy { id: leaves; target: side; signalName: "done" }

    TestCase {
        name: "ProgramSide"
        when: windowShown

        function init() {
            side.chosen = "";
            side.cursor = "";
            for (const spy of [picked, wanted, menus, renames, deletes, shifts, leaves])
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
