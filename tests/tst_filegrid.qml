// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit
import Mgem.Files

Item {
    width: 480
    height: 300

    function entries(names: var): var {
        return names.map(name => ({ uri: "file:///tmp/" + name, name, folder: false, icon: "text-x-generic", emblem: "" }));
    }

    FileGrid {
        id: grid
        anchors.fill: parent
    }

    SignalSpy { id: opens; target: grid; signalName: "opened" }
    SignalSpy { id: menus; target: grid; signalName: "menuRequested" }
    SignalSpy { id: renames; target: grid; signalName: "renameRequested" }
    SignalSpy { id: drops; target: grid; signalName: "dropped" }
    SignalSpy { id: refusals; target: grid; signalName: "dropRefused" }
    SignalSpy { id: trashes; target: grid; signalName: "trashRequested" }

    TestCase {
        name: "FileGrid"
        when: windowShown

        function init() {
            grid.items = parent.entries(["apple", "banana", "bread", "cheese", "egg", "a very long name that cannot fit"]);
            grid.currentIndex = -1;
            grid.typed = "";
            grid.forceActiveFocus();
            opens.clear();
            menus.clear();
            wait(0);
        }

        function middle(index: int): point {
            const cell = grid.itemAtIndex(index);
            return Qt.point(cell.x - grid.contentX + 50, cell.y - grid.contentY + 40);
        }

        function test_click_and_empty_space() {
            mouseClick(grid, middle(1).x, middle(1).y);
            compare(grid.selected.name, "banana");
            compare(opens.count, 0);
            mouseClick(grid, 240, 290);
            compare(grid.selected, null);
        }

        function test_where_files_land() {
            const items = parent.entries(["box", "letter", "stick"]);
            items[0].folder = true;
            items[2].drive = true;
            grid.items = items;
            grid.takes = item => item.folder;
            grid.refuses = item => !!item.drive;
            wait(0);
            const land = (index, uris, movable) => {
                drops.clear();
                refusals.clear();
                grid.land(uris, middle(index).x, middle(index).y, movable);
                return drops.count > 0 ? [drops.signalArguments[0][1]?.name ?? "", drops.signalArguments[0][2]] : refusals.count;
            };
            compare(land(0, ["file:///a"], true), ["box", false]);
            compare(land(0, ["file:///a"], false), ["box", true], "what another program gives is copied");
            compare(land(1, ["file:///a"], true), ["", false], "a file takes nothing");
            compare(land(0, [items[0].uri], true), ["", false], "nor does a folder take itself");
            compare(land(2, ["file:///a"], true), 1, "a drive that refuses gets nothing, and neither does the grid");
        }

        function test_keys_for_changes() {
            keyClick(Qt.Key_F2);
            keyClick(Qt.Key_Delete);
            compare([renames.count, trashes.count], [0, 0], "nothing is selected");
            grid.currentIndex = 1;
            keyClick(Qt.Key_F2);
            keyClick(Qt.Key_Delete);
            compare(renames.signalArguments[0][0].name, "banana");
            compare(trashes.signalArguments[0][0].name, "banana");
        }

        function test_double_click() {
            mouseDoubleClickSequence(grid, middle(2).x, middle(2).y);
            compare(opens.count, 1);
            compare(opens.signalArguments[0][0].name, "bread");
        }

        function test_menu() {
            mouseClick(grid, middle(3).x, middle(3).y, Qt.RightButton);
            compare(menus.count, 1);
            compare(grid.selected.name, "cheese");
            compare(Math.round(menus.signalArguments[0][0]), Math.round(middle(3).x));
            mouseClick(grid, 240, 290, Qt.RightButton);
            compare(menus.count, 2);
            compare(grid.selected, null);
            mouseDoubleClickSequence(grid, middle(3).x, middle(3).y, Qt.RightButton);
            compare(opens.count, 0);
        }

        function test_keys() {
            compare(grid.columns, 4);
            Theme.fontSize = 20;
            compare(grid.columns, 2);
            Theme.fontSize = 14;
            keyClick(Qt.Key_Right);
            compare(grid.currentIndex, 0);
            keyClick(Qt.Key_Right);
            compare(grid.currentIndex, 1);
            keyClick(Qt.Key_Down);
            compare(grid.currentIndex, 5);
            keyClick(Qt.Key_Home);
            compare(grid.currentIndex, 0);
            keyClick(Qt.Key_End);
            compare(grid.currentIndex, 5);
            keyClick(Qt.Key_Return);
            compare(opens.count, 1);
            keyClick(Qt.Key_Escape);
            compare(grid.currentIndex, -1);
            keyClick(Qt.Key_Return);
            compare(opens.count, 1);
        }

        function test_letters() {
            keyClick("b");
            compare(grid.selected.name, "banana");
            keyClick("r");
            compare(grid.selected.name, "bread");
            grid.typed = "";
            findPause();
            keyClick("b");
            compare(grid.selected.name, "banana");
        }

        function test_space_in_a_name() {
            keyClick(Qt.Key_Space);
            compare(grid.selected, null);
            for (const key of ["a", " ", "v"])
                keyClick(key);
            compare(grid.selected.name, "a very long name that cannot fit");
        }

        function findPause() {
            wait(1050);
        }

        function test_keys_bring_the_item_into_view() {
            const names = [];
            for (let i = 0; i < 100; i++)
                names.push("file" + i);
            grid.items = parent.entries(names.concat("zebra"));
            const inView = () => {
                const top = grid.currentItem.y - grid.contentY;
                return top >= 0 && top + grid.cellHeight <= grid.height;
            };
            for (const key of ["z", Qt.Key_Home, Qt.Key_End, Qt.Key_Up, Qt.Key_PageUp, Qt.Key_PageUp]) {
                keyClick(key);
                verify(inView(), "after " + key);
            }
        }

        function test_click_does_not_scroll() {
            const names = [];
            for (let i = 0; i < 100; i++)
                names.push("file" + i);
            grid.items = parent.entries(names);
            const before = grid.contentY;
            mouseClick(grid, 60, 285);
            verify(grid.selected);
            compare(grid.contentY, before);
        }

        function test_long_names() {
            const name = findChild(grid.itemAtIndex(5), "name");
            verify(name.truncated);
            grid.currentIndex = 5;
            verify(!name.truncated);
            verify(name.lineCount > 1);
        }

        function test_only_what_is_in_view() {
            const names = [];
            for (let i = 0; i < 20000; i++)
                names.push("file" + i);
            grid.items = parent.entries(names);
            grid.select("file:///tmp/file15000");
            compare(grid.selected.name, "file15000");
            verify(grid.contentY > 100000);
            verify(grid.itemAtIndex(15000) !== null);
            compare(grid.itemAtIndex(0), null);
        }

        function test_selection_that_is_gone() {
            grid.currentIndex = 4;
            grid.items = [];
            compare(grid.selected, null);
            keyClick(Qt.Key_Down);
            grid.select("file:///tmp/none");
            compare(grid.currentIndex, -1);
        }

        function test_gaps() {
            const some = parent.entries(["a", "b"]);
            grid.items = [some[0], null, null, some[1], null];
            verify(!findChild(grid, "cell1").visible);
            grid.currentIndex = 0;
            keyClick(Qt.Key_Right);
            compare(grid.selected, some[1], "an arrow passes over them");
            keyClick(Qt.Key_Right);
            compare(grid.selected, some[1], "and stays when there is nothing after them");
            keyClick(Qt.Key_Left);
            compare(grid.selected, some[0]);
            keyClick("b");
            compare(grid.selected, some[1]);
        }
    }
}
