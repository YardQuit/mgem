// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit
import Mgem.Files
import "../qml/Mgem/Launcher/ProgramRules.js" as ProgramRules

Item {
    id: scene
    width: 480
    height: 340

    function entries(names: var): var {
        return names.map(name => ({ uri: "file:///tmp/" + name, name, folder: false, icon: "text-x-generic", emblem: "" }));
    }

    FileSearch {
        id: search
        width: parent.width
        height: implicitHeight
        grid: grid
    }

    FileGrid {
        id: grid
        anchors { top: search.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
    }

    SignalSpy { id: opens; target: grid; signalName: "opened" }
    SignalSpy { id: backs; target: search; signalName: "backRequested" }
    SignalSpy { id: trashes; target: grid; signalName: "trashRequested" }
    SignalSpy { id: copies; target: grid; signalName: "copyRequested" }
    SignalSpy { id: renames; target: grid; signalName: "renameRequested" }

    TestCase {
        name: "FileSearch"
        when: windowShown

        readonly property var usual: ["apple", "Banana", "bread", "cheese", "Crème brûlée", "pineapple"]

        function box(): var {
            return findChild(search, "box");
        }

        function shown(): string {
            return grid.items.map(item => item.name).join();
        }

        function marked(): string {
            return grid.chosen.map(item => item.name).join();
        }

        function type(text: string) {
            for (const letter of text)
                keyClick(letter);
        }

        function init() {
            search.close();
            grid.fileView = "icons";
            grid.ready = true;
            search.show(scene.entries(usual), []);
            grid.currentIndex = -1;
            grid.marks = ({});
            grid.takeKeyboard();
            for (const spy of [opens, backs, trashes, copies, renames])
                spy.clear();
            wait(0);
        }

        function test_what_was_typed_elsewhere_goes_to_the_box() {
            search.type("a");
            keyClick("p");
            compare([search.open, box().text, shown()], [true, "ap", "apple,pineapple"]);
            grid.takeKeyboard();
            search.type("p");
            keyClick("l");
            compare(box().text, "appl", "and the box has the keyboard");
        }

        function test_nothing_until_something_is_typed() {
            compare([search.open, search.height, grid.y], [false, 0, 0]);
            keyClick(Qt.Key_Space);
            compare([search.open, box().text], [false, ""], "a space alone is no search");
            keyClick("a");
            compare([search.open, box().text], [true, "a"], "the first sign is in the box");
            verify(search.height > 20 && grid.y === search.height, "the files are pushed down");
            type("pp");
            compare([box().text, shown()], ["app", "apple,pineapple"], "anywhere in the name, in the order they had");
            compare(findChild(search, "count").text, "2 found");
        }

        function test_case_and_accents_do_not_count() {
            type("BRU");
            compare(shown(), "Crème brûlée");
            box().clear();
            search.find();
            type("banana");
            compare(shown(), "Banana");
        }

        function test_nothing_found() {
            type("zz");
            compare([shown(), findChild(search, "count").text], ["", "Nothing found."]);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Delete);
            compare([opens.count, trashes.count], [0, 0]);
        }

        function test_closing() {
            keyClick(Qt.Key_F, Qt.ControlModifier);
            compare([search.open, box().text, shown().split(",").length], [true, "", 6], "Ctrl+F opens it empty");
            keyClick(Qt.Key_Backspace);
            compare([search.open, backs.count], [false, 0]);
            type("ap");
            keyClick(Qt.Key_Backspace);
            compare([search.open, box().text], [true, "a"]);
            keyClick(Qt.Key_Backspace);
            compare([search.open, shown().split(",").length, backs.count], [false, 6, 0], "emptying it closes it");
            keyClick(Qt.Key_Backspace);
            compare(backs.count, 1, "without a box Backspace goes up");
            type("ap");
            keyClick(Qt.Key_Escape);
            compare([search.open, box().text, shown().split(",").length], [false, "", 6]);
            type("ch");
            compare(box().text, "ch", "what was typed before is gone");
            mouseClick(findChild(search, "closeSearch"));
            compare(search.open, false);
            keyClick("e");
            compare(box().text, "e", "typing goes on after the close mark");
        }

        function test_what_is_marked_stays_marked() {
            const names = [];
            for (let i = 0; i < 100; i++)
                names.push("file" + i);
            search.show(scene.entries(names), []);
            type("file9");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_End);
            compare(marked(), "file99");
            keyClick(Qt.Key_Escape);
            wait(0);
            compare([marked(), grid.currentIndex], ["file99", 99]);
            const top = grid.currentItem.y - grid.contentY;
            verify(top >= 0 && top + grid.cellHeight <= grid.height, "and in view");
        }

        function test_what_is_hidden_is_not_marked() {
            grid.selectAll();
            type("app");
            compare(marked(), "apple,pineapple");
            type("le");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Delete);
            compare(trashes.signalArguments[0][0].map(item => item.name), ["apple", "pineapple"]);
            // The window says so when something is done to files.
            search.forget();
            keyClick(Qt.Key_Escape);
            compare(marked(), "apple,pineapple", "what was done to files holds");
        }

        function mark(names: var) {
            grid.marks = grid.all(names.map(name => "file:///tmp/" + name));
        }

        function test_marks_come_back_data() {
            return [{ tag: "Escape" }, { tag: "close mark" }, { tag: "emptied" }];
        }

        function test_marks_come_back(row) {
            mark(["cheese", "Banana"]);
            type("ap");
            compare(marked(), "", "nothing hidden counts as marked");
            if (row.tag === "Escape")
                keyClick(Qt.Key_Escape);
            else if (row.tag === "close mark")
                mouseClick(findChild(search, "closeSearch"));
            else {
                keyClick(Qt.Key_Backspace);
                keyClick(Qt.Key_Backspace);
            }
            compare([search.open, marked()], [false, "Banana,cheese"]);
        }

        function test_marking_in_the_search_holds() {
            mark(["cheese"]);
            type("ap");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Escape);
            compare(marked(), "apple");
            type("ch");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Escape);
            compare(marked(), "cheese");
        }

        function test_a_file_deleted_meanwhile_stays_gone() {
            mark(["bread", "cheese"]);
            type("ap");
            search.show(scene.entries(usual.filter(name => name !== "cheese")), []);
            keyClick(Qt.Key_Escape);
            compare(marked(), "bread");
        }

        function test_a_rename_in_the_search() {
            mark(["apple", "cheese"]);
            type("app");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_F2);
            compare(renames.signalArguments[0][0].name, "apple");
            const next = usual.map(name => name === "apple" ? "apricot" : name);
            search.show(scene.entries(next), ["file:///tmp/apricot"]);
            compare([search.open, marked()], [false, "apricot"], "the old marks are gone");
        }

        function test_a_rename_that_still_fits() {
            mark(["apple", "cheese"]);
            type("app");
            const next = usual.map(name => name === "apple" ? "apple pie" : name);
            search.show(scene.entries(next), ["file:///tmp/apple pie"]);
            keyClick(Qt.Key_Escape);
            compare(marked(), "apple pie");
        }

        function test_dragging_away_keeps_what_is_marked_now() {
            mark(["apple", "cheese"]);
            type("app");
            grid.carried();
            keyClick(Qt.Key_Escape);
            compare(marked(), "apple");
        }

        function test_into_the_files_and_back() {
            type("e");
            compare(marked(), "");
            keyClick(Qt.Key_Delete);
            keyClick(Qt.Key_Left);
            compare([trashes.count, marked()], [0, ""], "in the box these are for the text");
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Down);
            compare(marked(), "apple");
            keyClick(Qt.Key_Right);
            compare(marked(), "bread");
            keyClick(Qt.Key_F2);
            keyClick(Qt.Key_Delete);
            keyClick(Qt.Key_C, Qt.ControlModifier);
            compare([renames.count, trashes.count, copies.count], [1, 1, 1]);
            keyClick(Qt.Key_A, Qt.ControlModifier);
            compare(marked(), shown());
            keyClick(Qt.Key_Up);
            compare(box().caret, true, "back in the box");
            keyClick(Qt.Key_Delete);
            compare(trashes.count, 1);
            keyClick("a");
            compare(box().text, "ea");
        }

        function test_letters_in_the_files_go_to_the_box() {
            type("e");
            keyClick(Qt.Key_Down);
            keyClick("a");
            compare([box().text, shown()], ["ea", "bread,pineapple"]);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Backspace);
            compare([box().text, backs.count], ["e", 0]);
        }

        function test_return() {
            type("ea");
            keyClick(Qt.Key_Return);
            compare(opens.signalArguments[0][0].name, "bread", "the first");
            keyClick(Qt.Key_Escape);
            type("e");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Right);
            const name = marked();
            keyClick(Qt.Key_Return);
            compare(opens.signalArguments[1][0].name, name, "the marked one");
            grid.ready = false;
            keyClick(Qt.Key_Return);
            compare(opens.count, 2, "not while the folder is read");
        }

        function test_a_click_goes_to_the_files() {
            type("e");
            const cell = grid.itemAtIndex(1);
            mouseClick(grid, cell.x + 50, cell.y - grid.contentY + 40);
            const name = marked();
            keyClick(Qt.Key_Delete);
            compare([name !== "", trashes.count], [true, 1]);
            mouseClick(box());
            keyClick(Qt.Key_Delete);
            compare(trashes.count, 1, "and one in the box back to it");
        }

        function test_a_file_that_appears() {
            type("ap");
            search.show(scene.entries(usual.concat("apricot", "fig")), []);
            compare(shown(), "apple,pineapple,apricot");
        }

        function test_what_was_made_and_does_not_fit_is_shown() {
            type("ap");
            const next = scene.entries(usual.concat("apricot", "fig"));
            search.show(next, ["file:///tmp/apricot"]);
            compare([search.open, marked()], [true, "apricot"]);
            search.show(next, ["file:///tmp/fig"]);
            compare([search.open, marked(), shown().split(",").length], [false, "fig", 8]);
        }

        function test_programs_as_they_are_ranked() {
            const before = search.match;
            search.match = (items, text) => ProgramRules.ranked(items, text);
            const programs = scene.entries(["Disk Image Writer", "Image Viewer", "Krita"]);
            Object.assign(programs[2], { value: "krita", detail: "Painting", words: "image;décor;" });
            search.show(programs, []);
            type("image");
            compare(shown(), "Image Viewer,Disk Image Writer,Krita");
            box().clear();
            search.find();
            type("decor");
            compare(shown(), "Krita");
            search.match = before;
        }

        function test_every_view_data() {
            return [{ tag: "icons" }, { tag: "list" }, { tag: "details" }];
        }

        function test_every_view(row) {
            grid.fileView = row.tag;
            wait(0);
            type("e");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Down);
            verify(marked() !== "" && marked() !== "apple", "down goes on in the files");
            keyClick(Qt.Key_Up);
            keyClick(Qt.Key_Up);
            compare(box().caret, true);
        }

        function test_many_files_data() {
            return [{ tag: "plain", stem: "file" }, { tag: "accents", stem: "brûlée" }];
        }

        function test_many_files(row) {
            const lines = [];
            for (let i = 0; i < 20000; i++)
                lines.push("file:///tmp/" + encodeURIComponent(row.stem + " number " + i + ".txt")
                    + "\t1\t(regular)\tstandard::fast-content-type=text/plain");
            search.show(Listing.parse(lines.join("\n"), {}), []);
            wait(0);
            const times = [];
            const timed = key => {
                gc();
                const start = Date.now();
                keyClick(key);
                times.push(Date.now() - start);
            };
            for (const key of ["n", "u", "m", "b", "e", "r", " ", "1", "9", Qt.Key_Backspace, Qt.Key_Backspace, Qt.Key_Down,
                    Qt.Key_Down, Qt.Key_End, Qt.Key_Home, Qt.Key_Escape])
                timed(key);
            grid.selectAll();
            for (const key of ["n", "u", Qt.Key_Escape])
                timed(key);
            console.info(row.tag + ": ms for each key " + times.join(" "));
            // Far over what is measured, so that only work that grows with the square of the files fails.
            verify(Math.max(...times) < 1000);
        }
    }
}
