// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit

Item {
    width: 300
    height: 100

    Button {
        id: button
        x: 20
        y: 20
        text: "Save"
    }

    SignalSpy { id: clicks; target: button; signalName: "clicked" }

    TestCase {
        name: "Button"
        when: windowShown

        function init() {
            button.enabled = true;
            button.checked = false;
            button.primary = false;
            button.focus = false;
            clicks.clear();
        }

        function test_mouse() {
            mouseClick(button);
            compare(clicks.count, 1);
            mousePress(button);
            verify(button.inverted);
            mouseMove(button, 20, 60);
            verify(!button.inverted);
            mouseRelease(button, 20, 60);
            compare(clicks.count, 1);
        }

        function test_keys() {
            button.forceActiveFocus();
            keyClick(Qt.Key_Space);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Enter);
            compare(clicks.count, 3);
            keyClick(Qt.Key_A);
            compare(clicks.count, 3);
        }

        function test_a_font_size_of_its_own() {
            const height = button.implicitHeight, width = button.implicitWidth;
            button.fontSize = 20;
            compare(button.implicitHeight, 34);
            verify(button.implicitWidth > width, "as in a menu bar with large text");
            button.fontSize = Qt.binding(() => Theme.fontSize);
            compare(button.implicitHeight, height);
        }

        function test_disabled() {
            button.enabled = false;
            mouseClick(button);
            compare(clicks.count, 0);
            compare(findChild(button, "face").border.color, Theme.dim);
        }

        function test_looks() {
            verify(!findChild(button, "ring").visible);
            button.primary = true;
            verify(findChild(button, "ring").visible);
            button.checked = true;
            compare(findChild(button, "face").color, Theme.ink);
        }
    }
}
