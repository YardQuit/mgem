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

    // In Tab's order after the first one.
    TextInput {
        id: box
        x: 110
        y: 24
        width: 60
        activeFocusOnTab: true
    }

    Button {
        id: other
        x: 190
        y: 20
        text: "Cancel"
    }

    Component {
        id: opened
        Window {
            property alias button: inside
            width: 200
            height: 80
            Button {
                id: inside
                x: 20
                y: 20
                text: "Again"
            }
        }
    }

    Lined { id: bare }
    Item { id: plain }

    SignalSpy { id: clicks; target: button; signalName: "clicked" }

    TestCase {
        name: "Button"
        when: windowShown

        function line(of) {
            return findChild(of, "underline");
        }

        function lines() {
            return [line(button).visible, line(other).visible];
        }

        // Away from both, and then there again, so that the pointer has moved however it lay before.
        function point(at, x, y) {
            mouseMove(at.parent, 2, 90);
            mouseMove(at.parent, 3, 91);
            mouseMove(at, x ?? at.width / 2, y ?? at.height / 2);
        }

        function init() {
            button.enabled = true;
            button.checked = false;
            button.primary = false;
            button.focus = false;
            other.focus = false;
            other.enabled = true;
            box.focus = false;
            mouseMove(button.parent, 2, 90);
            mouseMove(button.parent, 3, 91);
            LastUsed.keyboard = null;
            clicks.clear();
        }

        function test_no_line_until_a_key_moves_the_keyboard() {
            button.forceActiveFocus();
            compare(lines(), [false, false], "as when a window has just opened");
            keyClick(Qt.Key_Space);
            compare(lines(), [false, false], "pressing is not moving");
            keyClick(Qt.Key_Right);
            compare(lines(), [true, false]);
        }

        function test_the_line_follows_the_keyboard() {
            button.forceActiveFocus();
            keyClick(Qt.Key_Tab);
            verify(box.activeFocus);
            compare(lines(), [false, false]);
            keyClick(Qt.Key_Tab);
            verify(other.activeFocus, "and on from what is no button");
            compare(lines(), [false, true]);
            keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
            keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
            compare(lines(), [true, false]);
        }

        function test_tab_from_elsewhere_shows_the_line() {
            box.forceActiveFocus();
            keyClick(Qt.Key_Tab);
            verify(other.activeFocus);
            compare(lines(), [false, true]);
        }

        function test_a_click_that_moves_the_keyboard_is_no_key() {
            button.forceActiveFocus();
            mouseClick(box);
            verify(box.activeFocus);
            compare(LastUsed.keyboard, null);
        }

        function test_the_pointer() {
            point(button);
            compare(lines(), [true, false]);
            point(other);
            compare(lines(), [false, true]);
            other.enabled = false;
            compare(lines(), [false, false], "a disabled one has none");
            mouseMove(button.parent, 2, 90);
            compare(lines(), [false, false]);
        }

        function test_what_was_used_last_counts() {
            point(button);
            other.forceActiveFocus();
            compare(lines(), [true, false]);
            keyClick(Qt.Key_Left);
            compare(lines(), [false, true], "a key hides the pointer's line, also with the pointer still on it");
            mouseMove(button, 12, 9);
            compare(lines(), [true, false], "and moving the pointer the keyboard's");
            keyClick(Qt.Key_Up);
            compare(lines(), [false, true]);
            mouseMove(button.parent, 2, 90);
            compare(lines(), [false, false]);
        }

        function test_a_click_leaves_no_line() {
            button.forceActiveFocus();
            keyClick(Qt.Key_Right);
            mouseMove(other, 10, 10);
            mouseClick(other);
            verify(button.activeFocus, "a click does not take the keyboard");
            compare(lines(), [false, true], "the pointer's is under what it is on");
            mouseMove(button.parent, 2, 90);
            compare(lines(), [false, false]);
        }

        function test_a_click_where_the_pointer_lies_leaves_the_keyboard() {
            point(other);
            button.forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(lines(), [true, false]);
            mousePress(other);
            compare(lines(), [false, true]);
            mouseRelease(other);
        }

        function test_a_touch_leaves_no_line() {
            button.forceActiveFocus();
            keyClick(Qt.Key_Right);
            const finger = touchEvent(other);
            finger.press(0, other).commit();
            finger.release(0, other).commit();
            compare(lines(), [false, false]);
        }

        function test_the_first_tab_in_a_window_shows_the_line() {
            const window = createTemporaryObject(opened, parent);
            window.show();
            window.requestActivate();
            tryVerify(() => window.active);
            verify(!window.button.activeFocus);
            keyClick(Qt.Key_Tab);
            verify(window.button.activeFocus);
            verify(line(window.button).visible);
        }

        function test_a_window_shown_again_has_no_line() {
            const win = createTemporaryObject(opened, null);
            win.show();
            tryVerify(() => win.button.Window.contentItem !== null);
            win.requestActivate();
            win.button.forceActiveFocus();
            tryVerify(() => win.button.activeFocus);
            keyClick(Qt.Key_Right);
            // Keys go to the window of the test case.
            LastUsed.keys(win.button.Window.contentItem);
            verify(line(win.button).visible);
            win.hide();
            win.show();
            verify(!line(win.button).visible);
        }

        // A name more would hide an id of a window that makes a component from a button.
        function test_it_adds_no_other_names() {
            const names = Object.keys(bare).filter(name => !(name in plain) && !name.endsWith("Changed"));
            compare(names.sort(), ["clearance", "lined", "pixels"]);
        }

        function test_where_the_line_lies() {
            const under = line(button);
            compare([under.x, under.width, under.height], [6, button.width - 12, 2]);
            compare(under.y, button.height + 3);
            button.primary = true;
            compare(under.y, button.height + 6, "below the second ring");
            button.pixels.ratio = 1.25;
            for (const value of [under.x, under.y, under.width, under.height])
                fuzzyCompare(value * 1.25, Math.round(value * 1.25), 0.001);
            button.pixels.ratio = 1;
        }

        function test_an_accent_like_the_paper_gives_way_to_the_ink() {
            compare(line(button).color, Theme.accent);
            Theme.accentFaint = true;
            compare(line(button).color, Theme.ink);
            Theme.accentFaint = false;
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
