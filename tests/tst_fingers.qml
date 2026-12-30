// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Control
import Mgem.Fingers
import Mgem.Settings

Item {
    id: scene
    width: 720
    height: 600

    property list<string> log: []

    Panel {
        id: panel
        width: implicitWidth
        height: implicitHeight
        values: Look.settings("{}").values
        onFingerAsked: finger => scene.log.push("add " + finger)
        onFingerRemoved: finger => scene.log.push("remove " + finger)
        onChanged: changes => scene.log.push(JSON.stringify(changes))
    }

    TestCase {
        name: "Fingers"
        when: windowShown

        readonly property var words: findChild(panel, "words")
        readonly property var act: findChild(panel, "act")

        function show(changes) {
            panel.fingers = Object.assign({ present: true, allowed: true, stored: ["right-thumb"], adding: "",
                busy: false, message: "" }, changes);
        }

        // A line is put in order a moment after something appears in it.
        function press(button) {
            waitForPolish(panel.Window.window);
            panel.reveal(button);
            mouseClick(button);
        }

        function init() {
            scene.log = [];
            show({});
            panel.current = 6;
        }

        function test_report() {
            const text = "found 1 devices\nDevice at /net/reactivated/Fprint/Device/0\n"
                + "Using device /net/reactivated/Fprint/Device/0\n"
                + "Fingerprints for user dev on Some reader (press):\n - #0: right-thumb\n - #1: left-index-finger\n - #2: tail\n";
            compare(FingerRules.report(text),
                { device: "/net/reactivated/Fprint/Device/0", stored: ["left-index-finger", "right-thumb"] });
            compare(FingerRules.report("Impossible to get devices: No devices available\n"), { device: "", stored: [] });
            compare(FingerRules.report("Using device /etc/passwd\n - #0: right-thumb\n"), { device: "", stored: [] });
        }

        function test_result() {
            compare(FingerRules.result("Enroll result: enroll-stage-passed"), "enroll-stage-passed");
            compare(FingerRules.result("Enrolling right-thumb finger."), "");
        }

        function test_ten_fingers() {
            for (const finger of FingerRules.all)
                compare(findChild(panel, finger).checked, finger === "right-thumb", finger);
            const last = findChild(panel, "right-little-finger");
            verify(last.mapToItem(panel, last.width, 0).x < panel.width - 10, "they fit beside each other");
        }

        function test_add() {
            press(findChild(panel, "left-index-finger"));
            compare(scene.log, ["add left-index-finger"]);
            show({ adding: "left-index-finger", busy: true, touches: 0, wanted: 5 });
            verify(words.text.includes("left index finger"));
            press(findChild(panel, "left-thumb"));
            compare(scene.log.length, 1, "one at a time");
            const empty = findChild(panel, "picture").source.toString();
            show({ adding: "left-index-finger", busy: true, touches: 3, wanted: 5, message: "Again." });
            compare(words.text, "Again.");
            verify(findChild(panel, "picture").source.toString() !== empty, "the picture fills");
            compare(act.text, "Stop");
            press(act);
            compare(scene.log[1], "add ");
        }

        function test_remove() {
            press(findChild(panel, "right-thumb"));
            compare(scene.log, [], "it asks first");
            verify(words.text.includes("right thumb"));
            compare(act.text, "Remove");
            press(act);
            compare(scene.log, ["remove right-thumb"]);
            verify(!act.visible);
        }

        function test_unlock_and_note() {
            press(findChild(panel, "fingerUnlock-false"));
            compare(scene.log, ['{"fingerUnlock":false}']);
            verify(!findChild(panel, "note").text.includes("authselect"));
            show({ allowed: false });
            verify(findChild(panel, "note").text.includes("authselect"));
        }
    }
}
