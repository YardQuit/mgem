// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Toolkit"

Item {
    id: scene

    property int frames: 0

    width: 300
    height: 200

    TextBox { id: box; width: 200 }
    TextEdit { id: edit; y: 60; width: 200; height: 40; color: "black"; cursorDelegate: Caret { field: edit } }

    Connections {
        target: box.Window.window

        function onFrameSwapped() {
            scene.frames++;
        }
    }

    TestCase {
        name: "Caret"
        when: windowShown

        // The pictures that are drawn in so many milliseconds.
        function drawn(time) {
            const before = scene.frames;
            wait(time);
            return scene.frames - before;
        }

        function test_rests_data() {
            return [{ tag: "a box", field: findChild(box, "input") }, { tag: "a text", field: edit }];
        }

        function test_rests(data) {
            data.field.forceActiveFocus();
            const caret = findChild(data.field, "caret");
            verify(caret !== null);
            caret.blinksFor = 1200;
            verify(drawn(1100) > 0, "it blinks while the box is in use");
            wait(800);
            compare(drawn(1600), 0, "and then draws nothing");
            verify(caret.visible, "the cursor stays");
            keyClick(Qt.Key_A);
            wait(100);
            verify(drawn(1000) > 0, "typing lets it blink again");
            wait(800);
            compare(drawn(1600), 0);
            data.field.focus = false;
            verify(!caret.visible, "only where what is typed goes");
            wait(300);
            compare(drawn(1600), 0, "nor where it has gone");
        }

        function test_no_cursor() {
            box.takeFocus();
            box.caret = false;
            verify(!findChild(box, "caret").visible);
            box.caret = true;
            verify(findChild(box, "caret").visible);
        }
    }
}
