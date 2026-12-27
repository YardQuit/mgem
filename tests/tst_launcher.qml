// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Launcher
import "../qml/Mgem/Launcher" as Inside

Item {
    id: scene
    width: 600
    height: 500

    function program(name: string, detail: string, words: string): var {
        return { value: name.toLowerCase(), name, detail, words, icon: "application-x-executable" };
    }

    readonly property var programs: [
        program("Calculator", "", "sum;"), program("Files", "File manager", "folder;"),
        program("Firefox", "Web browser", "internet;"), program("GNU Image Editor", "", "photo;"),
        program("Profiler", "", ""), program("Web Mail", "", "")
    ]

    Inside.LauncherBox {
        id: box
        width: 560
        programs: scene.programs
    }

    SignalSpy { id: starts; target: box; signalName: "started" }

    TestCase {
        name: "Launcher"
        when: windowShown

        function init() {
            box.text = "";
            findChild(box, "list").currentIndex = 0;
            findChild(box, "entry").takeFocus();
            starts.clear();
            wait(0);
        }

        function names(text: string): string {
            return ProgramRules.ranked(scene.programs, text).map(item => item.name).join(", ");
        }

        function test_ranked() {
            compare(names("fi"), "Files, Firefox, Profiler", "the beginning first, then within");
            compare(names("web"), "Web Mail, Firefox", "a name before what is said about it");
            compare(names("ed im"), "GNU Image Editor", "the words in any order");
            compare(names("web fox"), "Firefox");
            compare(names("  PHOTO "), "GNU Image Editor");
            compare(names("nothing"), "");
            compare(names(""), scene.programs.map(item => item.name).join(", "));
            compare(names(".*("), "", "signs mean themselves");
        }

        function test_typing_and_return() {
            for (const letter of "fi")
                keyClick(letter);
            wait(0);
            keyClick(Qt.Key_Return);
            compare(starts.signalArguments[0][0], "files");
        }

        function test_the_first_is_lit_again() {
            keyClick("f");
            wait(0);
            keyClick(Qt.Key_Down);
            compare(findChild(box, "list").currentIndex, 1);
            keyClick("i");
            wait(0);
            compare(findChild(box, "list").currentIndex, 0);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(starts.signalArguments[0][0], "firefox");
        }

        function test_return_right_after_a_letter() {
            for (let i = 0; i < 4; i++)
                keyClick(Qt.Key_Down);
            keyClick("f");
            keyClick(Qt.Key_Return);
            compare(starts.count, 1);
            compare(starts.signalArguments[0][0], "files");
        }

        function test_ends_of_the_list() {
            keyClick(Qt.Key_Up);
            compare(findChild(box, "list").currentIndex, 0);
            keyClick(Qt.Key_PageDown);
            compare(findChild(box, "list").currentIndex, 5);
        }

        function test_whole_rows() {
            const list = findChild(box, "list");
            box.programs = Array.from({ length: 30 }, (_, i) => scene.program("Program " + i, "", ""));
            tryCompare(list, "count", 30);
            const row = findChild(box, "item0").height;
            compare(list.height, 8 * row);
            verify(box.height - list.y - list.height >= 8, "there is a margin below the last one");
            for (let i = 0; i < 11; i++)
                keyClick(Qt.Key_Down);
            compare(list.contentY % row, 0);
            mouseWheel(list, 50, 50, 0, -50);
            tryVerify(() => !list.moving && list.contentY % row === 0);
            box.programs = Qt.binding(() => scene.programs);
            tryCompare(list, "count", 6);
        }

        function test_nothing_found() {
            for (const letter of "zzz")
                keyClick(letter);
            wait(0);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Down);
            compare(starts.count, 0);
        }

        function test_click() {
            mouseClick(findChild(box, "item2"));
            compare(starts.signalArguments[0][0], "firefox");
        }
    }
}
