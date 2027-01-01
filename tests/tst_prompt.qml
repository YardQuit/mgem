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

    // The same on the lowest screen, with a margin.
    PromptDialog {
        id: low
        x: 1000
        width: implicitWidth
        height: implicitHeight
        most: 456
        action: "org.mgem.test"
        person: "Somebody"
        question: "Password:"
        others: true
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

        function test_a_long_message_is_scrolled() {
            const message = findChild(low, "message"), scroll = findChild(low, "scroll"), further = findChild(low, "further");
            const ok = findChild(low, "ok"), full = low.implicitHeight;
            low.message = "Set the clock";
            verify(!further.visible);
            verify(low.implicitHeight < 456);
            for (const text of ["word ".repeat(4000), "x".repeat(2000), "\u4e00".repeat(2000), "\u05d0\u05d1 ".repeat(1000), "\u00a0".repeat(3000) + "end"]) {
                low.message = text;
                tryCompare(low, "implicitHeight", 456);
                compare([message.truncated, message.text, message.contentWidth <= message.width + 1], [false, text, true]);
                verify(ok.mapToItem(low, 0, ok.height).y < 456, "the buttons stay in the window");
                verify(scroll.height > 40, "and some lines of it are seen");
                compare([scroll.contentY, further.visible], [0, true]);
                verify(further.text.includes("more"), "it says that there is more");
                verify(further.mapToItem(low, 0, 0).y >= scroll.mapToItem(low, 0, scroll.height).y, "not over the text");
            }
            findChild(low, "answer").takeFocus();
            keyClick("a");
            keyClick(Qt.Key_PageDown);
            tryVerify(() => scroll.contentY > scroll.height / 2);
            // The page glides to its place.
            wait(300);
            const paged = scroll.contentY;
            keyClick(Qt.Key_Up);
            tryVerify(() => scroll.contentY < paged);
            compare(low.typed, "a", "the box keeps the keyboard");
            for (let i = 0; i < 200 && further.text.includes("more"); i++) {
                keyClick(Qt.Key_PageDown);
                wait(20);
            }
            tryVerify(() => scroll.contentY >= scroll.contentHeight - scroll.height - 1);
            verify(!further.text.includes("more"));
            low.message = "word ".repeat(3000);
            compare(scroll.contentY, 0, "another one begins at its beginning");
            keyClick(Qt.Key_PageDown);
            tryVerify(() => scroll.contentY > 0);
            low.message = "words ".repeat(3000);
            wait(300);
            compare(scroll.contentY, 0, "also one that comes while the last one glides");
            low.ready = false;
            keyClick(Qt.Key_PageDown);
            tryVerify(() => scroll.contentY > 0, 1000, "also while an answer is checked");
            low.ready = true;
            findChild(dialog, "answer").takeFocus();
        }

        function test_what_a_message_can_hold() {
            compare(PromptRules.words("\n    Set the\n    clock\n  "), "Set the clock", "the lines of a file are one paragraph");
            compare(PromptRules.words("a\u202eb\u2028c\rd\u200be"), "a\ufffdb\ufffdc\ufffdd\ufffde");
            compare(PromptRules.words("Zoe\u0308 \u0e01\u0e35\u0e48"), "Zoe\u0308 \u0e01\u0e35\u0e48", "marks over letters stay");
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
