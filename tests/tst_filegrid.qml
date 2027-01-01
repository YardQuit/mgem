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

    FileColumns { id: columns; width: parent.width; grid: grid }

    SignalSpy { id: orders; target: columns; signalName: "orderRequested" }
    SignalSpy { id: opens; target: grid; signalName: "opened" }
    SignalSpy { id: menus; target: grid; signalName: "menuRequested" }
    SignalSpy { id: renames; target: grid; signalName: "renameRequested" }
    SignalSpy { id: drops; target: grid; signalName: "dropped" }
    SignalSpy { id: copies; target: grid; signalName: "copyRequested" }
    SignalSpy { id: pastes; target: grid; signalName: "pasteRequested" }
    SignalSpy { id: trashes; target: grid; signalName: "trashRequested" }

    TestCase {
        name: "FileGrid"
        when: windowShown

        function init() {
            grid.parent.width = 480;
            grid.fileView = "icons";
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

        function test_one_click_opens() {
            grid.oneClick = true;
            mouseClick(grid, middle(1).x, middle(1).y);
            compare(opens.count, 1);
            compare(opens.signalArguments[0][0].name, "banana");
            mouseClick(grid, middle(2).x, middle(2).y, Qt.LeftButton, Qt.ControlModifier);
            mouseClick(grid, middle(3).x, middle(3).y, Qt.LeftButton, Qt.ShiftModifier);
            mouseClick(grid, middle(0).x, middle(0).y, Qt.RightButton);
            compare(opens.count, 1, "these only select");
            // Longer than a double click lasts.
            wait(600);
            mouseDoubleClickSequence(grid, middle(4).x, middle(4).y);
            compare(opens.count, 2, "twice out of habit opens once");
            grid.oneClick = false;
        }

        function test_a_click_is_for_what_was_pressed() {
            grid.oneClick = true;
            const at = middle(1);
            mousePress(grid, at.x, at.y);
            grid.show(parent.entries(["a new one", "apple", "banana", "bread", "cheese", "egg"]), []);
            mouseRelease(grid, at.x, at.y);
            compare(opens.count, 0, "another item came into its place");
            grid.ready = false;
            wait(600);
            mouseClick(grid, middle(0).x, middle(0).y);
            compare(opens.count, 0, "the folder is not read yet");
            grid.ready = true;
            grid.oneClick = false;
        }

        function test_icon_size_data() {
            return [{ tag: "small", size: 32 }, { tag: "usual", size: 48 }, { tag: "large", size: 96 }];
        }

        function test_icon_size(row) {
            Theme.iconSize = row.size;
            grid.forceLayout();
            const cell = grid.itemAtIndex(1), name = findChild(cell, "name");
            verify(name.y >= row.size, "the name is below the icon");
            verify(name.y + name.height <= cell.height);
            verify(grid.cellWidth > row.size + 20);
            mouseClick(grid, cell.x + cell.width / 2, cell.y - grid.contentY + row.size - 4);
            compare(grid.selected.name, "banana");
            grid.fileView = "list";
            compare(grid.iconSize, 24, "a list keeps its own");
            Theme.iconSize = 48;
        }

        function test_list() {
            grid.fileView = "list";
            wait(0);
            compare(grid.columns, 1);
            compare([grid.itemAtIndex(1).x, grid.itemAtIndex(1).y], [grid.itemAtIndex(0).x, grid.cellHeight]);
            mouseClick(grid, grid.width - 60, grid.cellHeight * 2.5 + 14);
            compare(grid.selected.name, "bread", "a line can be clicked at its end");
            keyClick(Qt.Key_Down);
            compare(grid.selected.name, "cheese");
            compare(grid.within(Qt.rect(20, grid.cellHeight + 2, 5, grid.cellHeight)), ["file:///tmp/banana", "file:///tmp/bread"]);
            compare([grid.sizeWidth, columns.height], [0, 0], "sizes are for the detailed one");
        }

        function test_details() {
            const items = parent.entries(["box", "letter"]);
            Object.assign(items[0], { folder: true, size: 0, modified: 1 });
            Object.assign(items[1], { size: 48213, modified: 1798498680 });
            grid.items = items;
            grid.fileView = "details";
            wait(0);
            const texts = index => ["size", "date"].map(name => findChild(grid.itemAtIndex(index), name).text);
            compare(texts(1), [Listing.sizeText(48213), Listing.dateText(1798498680)]);
            compare(texts(0)[0], "", "a folder has no size");
            verify(columns.height > 0);
            orders.clear();
            mouseClick(findChild(columns, "column-size"));
            compare(orders.signalArguments[0][0], "size");
            grid.parent.width = 380;
            verify(grid.sizeWidth > 0 && grid.dateWidth === 0, "a narrow window leaves the date out");
            grid.parent.width = 200;
            compare(grid.sizeWidth, 0, "and then the size");
        }

        function test_another_view_keeps_what_is_selected() {
            const names = [];
            for (let i = 0; i < 100; i++)
                names.push("file" + i);
            grid.items = parent.entries(names);
            grid.currentIndex = 90;
            for (const view of ["details", "icons", "list"]) {
                grid.fileView = view;
                wait(20);
                const top = grid.currentItem.y - grid.contentY;
                verify(top >= 0 && top + grid.cellHeight <= grid.height, "in view as " + view);
                compare(grid.selected.name, "file90");
            }
        }

        function test_where_files_land() {
            const items = parent.entries(["box", "letter"]);
            items[0].folder = true;
            grid.items = items;
            grid.takes = item => item.folder;
            wait(0);
            const land = (index, uris, movable) => {
                drops.clear();
                grid.land(uris, middle(index).x, middle(index).y, movable);
                return [drops.signalArguments[0][1]?.name ?? "", drops.signalArguments[0][2]];
            };
            compare(land(0, ["file:///a"], true), ["box", false]);
            compare(land(0, ["file:///a"], false), ["box", true], "what another program gives is copied");
            compare(land(1, ["file:///a"], true), ["", false], "a file takes nothing");
            compare(land(0, [items[0].uri], true), ["", false], "nor does a folder take itself");
        }

        function test_keys_for_changes() {
            keyClick(Qt.Key_F2);
            keyClick(Qt.Key_Delete);
            compare([renames.count, trashes.count], [0, 0], "nothing is selected");
            grid.currentIndex = 1;
            keyClick(Qt.Key_F2);
            keyClick(Qt.Key_Delete);
            compare(renames.signalArguments[0][0].name, "banana");
            compare(trashes.signalArguments[0][0].map(item => item.name), ["banana"]);
        }

        function names(): string {
            return grid.chosen.map(item => item.name).join();
        }

        function test_several_with_the_mouse() {
            const click = (index, modifiers) => mouseClick(grid, middle(index).x, middle(index).y, Qt.LeftButton, modifiers);
            click(1, Qt.NoModifier);
            click(3, Qt.ControlModifier);
            compare([names(), grid.selected], ["banana,cheese", null], "several are not the one that is selected");
            click(1, Qt.ControlModifier);
            compare([names(), grid.selected.name], ["cheese", "cheese"], "Ctrl takes one out again");
            click(1, Qt.NoModifier);
            click(4, Qt.ShiftModifier);
            compare(names(), "banana,bread,cheese,egg");
            click(0, Qt.ShiftModifier);
            compare(names(), "apple,banana", "Shift goes from the same one");
            mouseClick(grid, middle(1).x, middle(1).y, Qt.RightButton);
            compare(names(), "apple,banana", "the menu is for all of them");
            mouseClick(grid, middle(3).x, middle(3).y, Qt.RightButton);
            compare(names(), "cheese", "or for another one");
            click(4, Qt.ControlModifier);
            mousePress(grid, middle(3).x, middle(3).y);
            compare(names(), "cheese,egg", "they stay while they may be dragged");
            mouseRelease(grid, middle(3).x, middle(3).y);
            compare(names(), "cheese");
        }

        function test_several_with_the_keys() {
            grid.currentIndex = 1;
            keyClick(Qt.Key_Right, Qt.ShiftModifier);
            keyClick(Qt.Key_Right, Qt.ShiftModifier);
            compare(names(), "banana,bread,cheese");
            keyClick(Qt.Key_Left, Qt.ShiftModifier);
            compare(names(), "banana,bread");
            keyClick(Qt.Key_Home, Qt.ShiftModifier);
            compare(names(), "apple,banana");
            keyClick(Qt.Key_Left);
            compare(names(), "apple", "at the edge several become one");
            keyClick(Qt.Key_A, Qt.ControlModifier);
            compare(grid.chosen.length, 6);
            renames.clear();
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_F2);
            compare([opens.count, renames.count], [0, 0], "these are for one");
            trashes.clear();
            keyClick(Qt.Key_Delete);
            compare(trashes.signalArguments[0][0].length, 6);
            keyClick(Qt.Key_Escape);
            compare(names(), "");
        }

        function test_choosing_several() {
            grid.choosing = "several";
            const names = () => grid.chosen.map(item => item.name);
            grid.fileView = "list";
            keyClick(Qt.Key_Home);
            keyClick(Qt.Key_Down, Qt.ControlModifier);
            keyClick(Qt.Key_Down, Qt.ControlModifier);
            compare(names(), ["apple"], "Ctrl goes on without selecting");
            verify(findChild(grid.itemAtIndex(2), "present").visible, "and shows where it is");
            keyClick(Qt.Key_Space);
            compare(names(), ["apple", "bread"]);
            verify(!findChild(grid.itemAtIndex(2), "present").visible);
            keyClick(Qt.Key_Space);
            compare(names(), ["apple"]);
            keyClick(Qt.Key_Down);
            compare(names(), ["cheese"], "an arrow alone begins anew");
            grid.choosing = "";
        }

        function test_choosing_one() {
            grid.choosing = "one";
            const names = () => grid.chosen.map(item => item.name);
            keyClick(Qt.Key_Home);
            keyClick(Qt.Key_Right, Qt.ShiftModifier);
            compare(names(), ["banana"]);
            keyClick(Qt.Key_A, Qt.ControlModifier);
            compare(names(), ["banana"]);
            mouseClick(grid, middle(2).x, middle(2).y, Qt.LeftButton, Qt.ControlModifier);
            compare(names(), ["bread"]);
            mouseClick(grid, middle(0).x, middle(0).y, Qt.LeftButton, Qt.ShiftModifier);
            compare(names(), ["apple"]);
            mousePress(grid, 460, 290);
            mouseMove(grid, 200, 100);
            mouseMove(grid, 20, 20);
            mouseRelease(grid, 20, 20);
            verify(names().length <= 1, "no frame is drawn");
            grid.choosing = "";
        }

        function test_clipboard_keys() {
            copies.clear();
            pastes.clear();
            keyClick(Qt.Key_C, Qt.ControlModifier);
            compare(copies.count, 0, "nothing is selected");
            grid.currentIndex = 1;
            keyClick(Qt.Key_Right, Qt.ShiftModifier);
            keyClick(Qt.Key_C, Qt.ControlModifier);
            keyClick(Qt.Key_X, Qt.ControlModifier);
            compare(copies.signalArguments.map(given => [given[0].length, given[1]]), [[2, false], [2, true]]);
            grid.items = [];
            keyClick(Qt.Key_V, Qt.ControlModifier);
            compare(pastes.count, 1, "also in an empty folder");
        }

        function test_frame() {
            const from = middle(1), to = middle(2), frame = findChild(grid, "frame");
            // From the gap at the left of the second to the middle of the third.
            const draw = modifiers => {
                mousePress(grid, from.x - 47, from.y, Qt.LeftButton, modifiers);
                mouseMove(grid, from.x, from.y + 5, -1, Qt.LeftButton);
                mouseMove(grid, to.x, to.y + 5, -1, Qt.LeftButton);
            };
            draw(Qt.NoModifier);
            verify(frame.visible);
            compare(names(), "banana,bread");
            mouseMove(grid, from.x, from.y + 5, -1, Qt.LeftButton);
            compare(names(), "banana", "a smaller frame has less in it");
            mouseRelease(grid, from.x, from.y + 5);
            verify(!frame.visible);
            compare(names(), "banana");
            grid.currentIndex = 4;
            draw(Qt.ControlModifier);
            mouseRelease(grid, to.x, to.y + 5);
            compare(names(), "banana,bread,egg", "Ctrl adds to what was selected");
        }

        function test_frame_knows_where_items_are_data() {
            return [{ tag: "window", flow: GridView.FlowLeftToRight }, { tag: "desktop", flow: GridView.FlowTopToBottom }];
        }

        function test_frame_knows_where_items_are(row) {
            grid.flow = row.flow;
            // Every remainder of a line, at both flows.
            for (let size = 260; size < 480; size += 7) {
                grid.parent.width = size + 40;
                grid.parent.height = size;
                grid.forceLayout();
                for (let index = 0; index < 6; index++) {
                    const cell = grid.itemAtIndex(index);
                    if (cell)
                        compare(grid.within(Qt.rect(cell.x + 40, cell.y + 20, 5, 5)), [grid.items[index].uri], `${index} at ${size}`);
                }
            }
            grid.parent.width = 480;
            grid.parent.height = 300;
            grid.flow = GridView.FlowLeftToRight;
        }

        function test_selection_stays_when_the_folder_changes() {
            grid.currentIndex = 1;
            keyClick(Qt.Key_Right, Qt.ShiftModifier);
            let changes = 0;
            const count = () => changes++;
            grid.marksChanged.connect(count);
            grid.show(parent.entries(["aaa", "apple", "banana", "bread", "cheese"]), []);
            compare([names(), changes, grid.currentIndex], ["banana,bread", 0, 3]);
            grid.show(parent.entries(["aaa", "bread", "cheese"]), []);
            compare([names(), changes], ["bread", 1], "one that is gone is not selected");
            grid.show(parent.entries(["aaa", "banana", "bread", "cheese"]), []);
            compare(names(), "bread", "nor when it comes back");
            grid.show(grid.items, ["file:///tmp/aaa", "file:///tmp/cheese"]);
            compare(names(), "aaa,cheese");
            grid.marksChanged.disconnect(count);
        }

        function test_nothing_is_done_with_items_of_another_folder() {
            keyClick(Qt.Key_A, Qt.ControlModifier);
            grid.ready = false;
            for (const spy of [trashes, copies, opens, renames])
                spy.clear();
            keyClick(Qt.Key_Delete);
            keyClick(Qt.Key_X, Qt.ControlModifier);
            grid.currentIndex = 1;
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_F2);
            compare([trashes.count, copies.count, opens.count, renames.count], [0, 0, 0, 0]);
            grid.ready = true;
        }

        function test_shift_from_an_item_that_is_gone() {
            grid.currentIndex = 1;
            keyClick(Qt.Key_Right, Qt.ShiftModifier);
            grid.show(parent.entries(["bread", "cheese", "egg"]), []);
            mouseClick(grid, middle(2).x, middle(2).y, Qt.LeftButton, Qt.ShiftModifier);
            compare(names(), "egg");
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
