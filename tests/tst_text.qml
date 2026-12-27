// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Text

Item {
    width: 600
    height: 400

    Editor { id: editor; width: 600; height: 400 }

    TestCase {
        name: "Text"
        when: windowShown

        function init() {
            editor.readOnly = false;
            editor.wrap = true;
            editor.numbers = true;
        }

        function edit(): var { return findChild(editor, "edit"); }

        function test_nothing_is_lost() {
            const text = "caf\u00e9\u00a0!\n\tb\u2028c\u200b\n\n\ud83d\ude00\ufeff\n";
            editor.load(text);
            compare(editor.content(), text);
            compare(editor.modified, false);
            edit().cursorPosition = 3;
            editor.content();
            compare([edit().selectionStart, edit().selectionEnd, edit().cursorPosition], [3, 3, 3], "the cursor stays");
            edit().select(2, 5);
            compare(editor.content(), text);
            compare([edit().selectionStart, edit().selectionEnd, edit().cursorPosition], [2, 5, 5], "what was selected still is");
            edit().select(5, 2);
            editor.content();
            compare([edit().selectionStart, edit().selectionEnd, edit().cursorPosition], [2, 5, 2]);
        }

        function test_modified() {
            editor.load("one");
            editor.takeFocus();
            keyClick("x");
            verify(editor.modified);
            editor.undo();
            verify(!editor.modified, "taken back, nothing is to be saved");
            keyClick("y");
            const before = editor.changes;
            keyClick("z");
            editor.keep(before);
            verify(editor.modified, "the z came after it");
            editor.undo();
            editor.undo();
            verify(editor.modified, "as it was opened is not as it was saved");
            keyClick("y");
            keyClick("z");
            keyClick(Qt.Key_Backspace);
            editor.keep(editor.changes);
            verify(!editor.modified);
            editor.undo();
            verify(editor.modified, "the file has the y");
            editor.load("two");
            verify(!editor.canUndo && !editor.modified);
        }

        function test_locking_leaves_the_cursor() {
            editor.load("one two");
            edit().cursorPosition = 3;
            editor.readOnly = true;
            editor.readOnly = false;
            compare(edit().cursorPosition, 3);
        }

        function test_lines() {
            editor.load("one\ntwo\n\nfour");
            compare(editor.starts, [0, 4, 8, 9]);
            editor.goTo(4);
            compare([editor.line, editor.column], [3, 1]);
            editor.goTo(99);
            compare(editor.line, 3);
            tryVerify(() => findChild(editor, "number3")?.text === "4");
            verify(!findChild(editor, "number4"));
        }

        function test_numbers_follow() {
            editor.load(Array.from({ length: 500 }, (_, i) => i % 5 ? "line" : "long ".repeat(40)).join("\n"));
            editor.goTo(300);
            const view = findChild(editor, "view");
            verify(view.contentY > 0);
            wait(0);
            for (let i = 0; i < 5; i++) {
                const number = findChild(editor, "number" + i), line = Number(number.text) - 1;
                fuzzyCompare(number.y, edit().positionToRectangle(editor.starts[line]).y + edit().y - view.contentY, 1);
            }
            editor.numbers = false;
            compare(view.x, 0);
        }

        function test_a_long_text_is_no_burden() {
            const text = Array.from({ length: 20000 }, (_, i) => "line " + i + " with some words in it, and a few more").join("\n");
            for (const wrap of [true, false]) {
                editor.wrap = wrap;
                const start = Date.now();
                editor.load(text);
                editor.goTo(10000);
                editor.takeFocus();
                for (let i = 0; i < 5; i++) {
                    keyClick("x");
                    wait(0);
                }
                verify(Date.now() - start < 5000, Date.now() - start + " ms");
            }
        }

        function test_find() {
            editor.load("One two one");
            verify(editor.find("one", false));
            compare(edit().selectionStart, 0);
            editor.find("one", false);
            compare(edit().selectionStart, 8);
            editor.find("one", false);
            compare(edit().selectionStart, 0, "round to the first");
            editor.find("one", true);
            compare(edit().selectionStart, 8, "and to the last");
            editor.find("One", false);
            compare(edit().selectionStart, 0, "a capital letter counts when it is asked for");
            editor.find("One", false);
            compare(edit().selectionStart, 0);
            verify(!editor.find(".*", false), "signs mean themselves");
            verify(!editor.find("", false));
        }

        function test_replace() {
            editor.load("a\u00a0one, one, one");
            editor.find("one", false);
            verify(editor.replace("one", "none"));
            compare(editor.content(), "a\u00a0none, one, one");
            compare(edit().selectionStart, 8, "not within what was just put there");
            compare(editor.replaceAll("one", "$&1"), 3);
            compare(editor.content(), "a\u00a0n$&1, $&1, $&1");
            editor.undo();
            compare(editor.content(), "a\u00a0none, one, one", "all of it is one change");
            editor.load("aaa");
            edit().selectAll();
            editor.replace("a", "b");
            compare(editor.content(), "aaa", "only one that was found is replaced");
            editor.load("a\u00a0none, one, one");
            editor.readOnly = true;
            compare(editor.replaceAll("one", "x"), 0);
            editor.replace("one", "x");
            compare(editor.content(), "a\u00a0none, one, one");
        }
    }
}
