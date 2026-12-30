// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Shell

Item {
    id: scene
    width: 600
    height: 500

    PromptDialog {
        id: dialog
        width: implicitWidth
        height: implicitHeight
        message: "<b>Set the clock</b>"
        action: "org.mgem.test"
        person: "Somebody"
    }

    SignalSpy { id: accepts; target: dialog; signalName: "accepted" }
    SignalSpy { id: cancels; target: dialog; signalName: "cancelled" }
    SignalSpy { id: unheard; target: dialog; signalName: "unheard" }
    SignalSpy { id: people; target: dialog; signalName: "personRequested" }

    TestCase {
        name: "Prompt"
        when: windowShown

        readonly property var input: findChild(dialog, "input")

        function init() {
            dialog.typed = "";
            dialog.ready = true;
            dialog.secret = true;
            dialog.others = false;
            for (const spy of [accepts, cancels, people, unheard])
                spy.clear();
        }

        function test_typing() {
            keyClick("a");
            compare(dialog.typed, "a", "the box has the keyboard from the start");
            verify(input.displayText !== "a", "it is not shown");
            keyClick(Qt.Key_Return);
            compare([accepts.count, cancels.count], [1, 0]);
        }

        function test_ways_out() {
            keyClick(Qt.Key_Escape);
            mouseClick(findChild(dialog, "cancel"));
            mouseClick(findChild(dialog, "closeBox"));
            compare([accepts.count, cancels.count], [0, 3]);
        }

        function test_not_ready() {
            dialog.ready = false;
            keyClick("a");
            keyClick(Qt.Key_Return);
            mouseClick(findChild(dialog, "ok"));
            compare([dialog.typed, accepts.count, unheard.count], ["", 0, 2], "it says that somebody types");
            keyClick(Qt.Key_Escape);
            compare(cancels.count, 1, "it can still be given up");
            dialog.ready = true;
            keyClick("a");
            compare(dialog.typed, "a", "the keyboard comes back");
        }

        // Events of a key that is held cannot be made here, so the box is told of them.
        function test_a_key_held_from_before() {
            const box = findChild(dialog, "answer");
            const refused = (key, repeated) => {
                const event = { key: key, isAutoRepeat: repeated, accepted: false };
                box.keyPressed(event);
                return event.accepted;
            };
            verify(refused(Qt.Key_A, true), "its repeats are not typed");
            verify(!refused(Qt.Key_B, false));
            verify(!refused(Qt.Key_B, true), "but those of one that was pressed here");
            dialog.ready = false;
            dialog.ready = true;
            verify(refused(Qt.Key_B, true));
        }

        function test_keys_without_a_letter_are_no_typing() {
            dialog.ready = false;
            keyClick(Qt.Key_Shift);
            compare(unheard.count, 0);
        }

        function test_somebody_else() {
            verify(!findChild(dialog, "other").visible);
            dialog.others = true;
            tryVerify(() => findChild(dialog, "other").x > 0);
            mouseClick(findChild(dialog, "other"));
            compare(people.count, 1);
        }

        function test_notice() {
            const say = (trouble, finger, said) => PromptRules.notice({ trouble: trouble, finger: finger, said: said ?? "" });
            compare(PromptRules.notice(null), "");
            compare(say("", false), "");
            verify(say("", true).includes("reader"), "a finger is offered while the reader waits");
            verify(!say("password", false).includes("reader"), "and not without it");
            verify(say("password", true).includes("reader"));
            verify(!say("finger", false).includes("Touch"));
            verify(say("check", true) !== "");
            verify(PromptRules.notice({ trouble: "password", finger: false }, "once").includes("from the beginning"));
            verify(PromptRules.notice({ trouble: "password", finger: false }, "early").includes("too early"));
            verify(PromptRules.notice({ trouble: "password", finger: false }, "again").includes("Close it"));
            compare(say("password", true, "Locked\u202e"), "Locked\ufffd", "what PAM says comes first, without hidden signs");
        }

        function test_no_markup_and_no_jumps() {
            for (const name of ["message", "action", "person", "question", "notice"])
                compare(findChild(dialog, name).textFormat, Text.PlainText);
            const height = dialog.implicitHeight;
            dialog.notice = "A long message that says what is the matter, in more than one line of the window.";
            compare(dialog.implicitHeight, height);
        }
    }
}
