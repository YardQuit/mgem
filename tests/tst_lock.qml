// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Lock

Item {
    id: scene
    width: 500
    height: 400

    LockDialog {
        id: dialog
        width: implicitWidth
        height: implicitHeight
        time: "22:15"
        name: "<b>Somebody</b>"
        onEdited: text => typed = text
    }

    SignalSpy { id: accepts; target: dialog; signalName: "accepted" }
    SignalSpy { id: layouts; target: dialog; signalName: "layoutRequested" }

    TestCase {
        name: "Lock"
        when: windowShown

        readonly property var input: findChild(dialog, "input")

        function init() {
            dialog.typed = "";
            dialog.ready = true;
            dialog.secret = true;
            dialog.layout = "";
            accepts.clear();
        }

        function test_typing() {
            keyClick("a");
            keyClick("b");
            compare(dialog.typed, "ab", "the box has the keyboard from the start");
            verify(input.displayText !== "ab", "it is not shown");
            input.selectAll();
            keyClick(Qt.Key_Return);
            compare(accepts.count, 1);
            dialog.typed = "";
            compare(input.text, "", "another screen or the check empties it");
            keyClick("c");
            keyClick(Qt.Key_Escape);
            compare(dialog.typed, "");
        }

        function test_nothing_is_pasted() {
            dialog.secret = false;
            for (const letter of "abc")
                keyClick(letter);
            input.selectAll();
            input.copy();
            dialog.typed = "";
            keyClick("v", Qt.ControlModifier);
            compare(dialog.typed, "abc", "the clipboard works here");
            dialog.typed = "";
            dialog.secret = true;
            keyClick("v", Qt.ControlModifier);
            keyClick(Qt.Key_Insert, Qt.ShiftModifier);
            mouseClick(input, 20, 10, Qt.MiddleButton);
            compare(dialog.typed, "");
        }

        function test_not_ready() {
            dialog.ready = false;
            keyClick("a");
            keyClick(Qt.Key_Return);
            mouseClick(findChild(dialog, "unlock"));
            compare([dialog.typed, accepts.count], ["", 0]);
            dialog.ready = true;
            keyClick("a");
            compare(dialog.typed, "a", "the keyboard comes back");
        }

        function test_question_is_shown() {
            dialog.secret = false;
            keyClick("a");
            compare(input.displayText, "a");
        }

        function test_buttons() {
            mouseClick(findChild(dialog, "unlock"));
            compare(accepts.count, 1);
            verify(!findChild(dialog, "layout").visible);
            dialog.layout = "SE";
            // The row is put in order a moment later.
            tryVerify(() => findChild(dialog, "unlock").x > findChild(dialog, "layout").x && findChild(dialog, "layout").x > 0);
            mouseClick(findChild(dialog, "layout"));
            compare(layouts.count, 1);
            keyClick("a");
            compare(dialog.typed, "a", "the box keeps the keyboard");
        }

        function test_no_close_box_and_no_markup() {
            verify(!findChild(dialog, "closeBox").visible);
            compare(findChild(dialog, "name").textFormat, Text.PlainText);
            const height = dialog.implicitHeight;
            dialog.message = "A long message that says what is the matter, in more than one line of the window.";
            compare(dialog.implicitHeight, height);
        }
    }
}
