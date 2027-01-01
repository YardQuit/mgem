// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Capture
import Mgem.Hyprland
import Mgem.Screenshot
import Mgem.Toolkit

Item {
    id: page
    width: 640
    height: 360

    readonly property var size: [800, 450]

    // A window with a title bar, as pictures.seen has it, and one in front of it on the same screen and on another.
    readonly property var windows: [
        { screen: "ONE", used: true, place: [200, 100, 100, 50], around: [0, 0, 0, 0] },
        { screen: "TWO", used: false, place: [0, 0, 640, 360], around: [0, 0, 0, 0] },
        { screen: "ONE", used: false, place: [21, 49, 400, 200], around: [1, 29, 1, 18] },
        { screen: "ONE", used: false, place: [600, 300, 200, 200], around: [1, 1, 1, 1] },
        { screen: "ONE", used: false, place: [900, 300, 200, 200], around: [1, 1, 1, 1] }
    ]

    StillHands { id: hands }
    Window { id: other; width: 50; height: 50; transientParent: null }
    SignalSpy { id: unwanted; target: asker; signalName: "abandoned" }

    SignalSpy { id: chosen; target: chooser; signalName: "chosen" }
    SignalSpy { id: abandoned; target: chooser; signalName: "abandoned" }

    PartChooser {
        id: chooser
        anchors.fill: parent
        screenName: "ONE"
        size: page.size
        windows: page.windows
        pixels: PixelGrid { ratio: 1.25 }
        whole: !asker.visible
        Keys.forwardTo: [asker]

        // As over a choice for another program.
        Asker {
            id: asker
            visible: false
            text: "org.a.B asks"
            hands: hands
        }
    }

    TestCase {
        name: "Parts"

        function test_between() {
            compare(Parts.between({ x: 10, y: 10 }, { x: 30.4, y: 50 }, 1.25, page.size), [13, 13, 25, 50]);
            compare(Parts.between({ x: 30.4, y: 50 }, { x: 10, y: 10 }, 1.25, page.size), [13, 13, 25, 50]);
            compare(Parts.between({ x: 5, y: 5 }, { x: 5, y: 5 }, 1, page.size), [5, 5, 1, 1]);
            compare(Parts.between({ x: -50, y: -9 }, { x: 5000, y: 5000 }, 1.25, page.size), [0, 0, 800, 450]);
            compare(Parts.between({ x: 640, y: 360 }, { x: 640, y: 360 }, 1.25, page.size), [799, 449, 1, 1]);
            // Whatever the places, the part is of whole pixels on the screen.
            for (let i = 0; i < 2000; i++) {
                const place = () => ({ x: Math.random() * 900 - 130, y: Math.random() * 600 - 120 });
                const part = Parts.between(place(), place(), [1, 1.25, 1.6, 2][i % 4], page.size);
                verify(part.every(Number.isInteger) && part[0] >= 0 && part[1] >= 0 && part[2] > 0 && part[3] > 0
                    && part[0] + part[2] <= 800 && part[1] + part[3] <= 450, part.join());
            }
        }

        function test_windows() {
            compare(Parts.ofWindow(page.windows[2], true, 1, page.size), [20, 20, 402, 247]);
            compare(Parts.ofWindow(page.windows[2], false, 1, page.size), [21, 49, 400, 200]);
            compare(Parts.ofWindow(page.windows[2], true, 2, [1280, 720]), [40, 40, 804, 494]);
            compare(Parts.ofWindow(page.windows[3], true, 1, page.size), [599, 299, 201, 151], "cut at the edge");
            compare(Parts.ofWindow(page.windows[4], true, 1, page.size), null);
            compare(Parts.windowAt(page.windows, "ONE", { x: 210, y: 110 }), page.windows[0]);
            compare(Parts.windowAt(page.windows, "ONE", { x: 25, y: 25 }), page.windows[2], "by its title bar");
            compare(Parts.windowAt(page.windows, "TWO", { x: 25, y: 25 }), page.windows[1]);
            compare(Parts.windowAt(page.windows, "ONE", { x: 5, y: 5 }), null);
        }

        // A recording finds its part again by the window, so the two have to agree at every scale.
        function test_around() {
            compare(Parts.around(page.windows[2], true, 1, page.size), [1, 29, 1, 18, 0, 0]);
            compare(Parts.around(page.windows[2], false, 1.25, page.size), [0, 0, 0, 0, 0, 0]);
            // One that hangs over the left and the upper edge.
            const over = Object.assign({}, page.windows[2], { place: [-30, 9, 400, 200] });
            compare(Parts.around(over, true, 1, page.size), [1, 29, 1, 18, 31, 20]);
            for (const ratio of [1, 1.25, 1.5, 1.6, 2]) {
                const window = page.windows[2], [left, above, right, below] = Parts.around(window, true, ratio, [4000, 4000]);
                const own = Parts.ofWindow(window, false, ratio, [4000, 4000]);
                compare(Parts.ofWindow(window, true, ratio, [4000, 4000]),
                    [own[0] - left, own[1] - above, own[2] + left + right, own[3] + above + below], ratio);
            }
        }

        function test_moving() {
            compare(Parts.moved([5, 5, 100, 100], -10, 10, page.size), [0, 15, 100, 100]);
            compare(Parts.moved([690, 5, 100, 100], 50, 0, page.size), [700, 5, 100, 100]);
            compare(Parts.sized([5, 5, 10, 10], -20, 9999, page.size), [5, 5, 1, 445]);
            compare(Parts.pressed(null, Qt.Key_Up, 0, page.size), [200, 112, 400, 225]);
            compare(Parts.pressed([5, 5, 10, 10], Qt.Key_Tab, 0, page.size), undefined);
        }
    }

    TestCase {
        name: "ForAnotherProgram"
        when: windowShown

        function init() {
            asker.visible = true;
            // From outside, as a hand moves it.
            mouseMove(chooser, -50, 120);
            for (let x = 200; x <= 250; x += 10)
                mouseMove(chooser, x, 120);
            chooser.part = null;
            chooser.taken = null;
            chooser.forceActiveFocus();
            hands.forget("");
            for (const spy of [chosen, abandoned, unwanted])
                spy.clear();
        }
        function cleanup() { asker.visible = false; }

        function test_what_comes_too_early_is_dropped() {
            const note = findChild(asker, "asks"), before = note.text;
            for (let i = 0; i < 4; i++) {
                wait(400);
                keyClick(Qt.Key_Right);
                keyClick(Qt.Key_Return);
                mouseClick(chooser, 250, 120);
            }
            verify(!hands.over);
            compare(chooser.part, null);
            compare(chosen.count, 0);
            tryCompare(hands, "over", true);
            verify(note.text !== before);
            mouseClick(chooser, 250, 120);
            compare(chosen.count, 1);
        }

        // The pointer leaves and is at once in another place, as when a window over this one goes.
        function appear(x, y) {
            mouseMove(chooser, -50, 120);
            mouseMove(chooser, x, y);
            verify(!asker.moved);
        }

        function test_a_click_has_to_be_meant_for_this_window() {
            tryCompare(hands, "over", true);
            const note = findChild(asker, "asks"), before = note.text;
            appear(250, 120);
            // A hand that clicks and creeps on by less than it takes each time.
            for (let i = 0; i < 4; i++) {
                mouseMove(chooser, 250 + 10 * i, 120);
                mouseClick(chooser, 250 + 10 * i, 120);
                compare(chosen.count, 0);
                verify(asker.refused && hands.over);
                verify(note.text !== before, "it says why");
            }
            for (let i = 0; i < 3; i++)
                mouseMove(chooser, 280 - 10 * i, 120);
            verify(!asker.moved);
            mouseMove(chooser, 255, 120);
            verify(asker.moved && !asker.refused);
            mouseClick(chooser, 255, 120);
            compare(chosen.count, 1);
        }

        function test_keys_do_not_wait_for_the_pointer() {
            appear(250, 120);
            tryCompare(hands, "over", true);
            keyClick(Qt.Key_Right);
            wait(1100);
            keyClick(Qt.Key_Return);
            compare(chosen.count, 1);
        }

        function test_a_window_that_is_moved_moves_no_pointer() {
            appear(250, 120);
            mouseMove(chooser, 400, 300);
            verify(!asker.moved);
            // A quick hand has smaller steps before and after the large ones.
            for (const x of [390, 375, 300, 285, 280])
                mouseMove(chooser, x, 300);
            verify(asker.moved);
        }

        function test_coming_in_slowly_over_the_edge() {
            appear(250, 358);
            mouseMove(chooser, 250, 350);
            verify(!asker.moved);
            mouseMove(chooser, 250, 345);
            verify(asker.moved, "the margin is not as wide as the way that it takes elsewhere");
        }

        function test_another_window_takes_the_keyboard_data() {
            return [{ tag: "a menu of its own", busy: true, menu: true },
                { tag: "another program", busy: false, menu: false },
                { tag: "another program, which closes the menu", busy: true, menu: false }];
        }
        function test_another_window_takes_the_keyboard(data) {
            verify(asker.moved);
            tryCompare(hands, "over", true);
            asker.busy = data.busy;
            other.show();
            other.requestActivate();
            tryCompare(other, "active", true);
            asker.busy = data.menu;
            wait(300);
            // To the window while another one has the keyboard.
            appear(200, 120);
            for (let x = 210; x <= 250; x += 10)
                mouseMove(chooser, x, 120);
            verify(asker.moved);
            wait(150);
            page.Window.window.requestActivate();
            tryCompare(page.Window.window, "active", true);
            compare(asker.moved, data.menu);
            compare(hands.over, data.menu);
            asker.busy = false;
            other.close();
            for (let x = 240; x >= 220; x -= 10)
                mouseMove(chooser, x, 120);
            verify(asker.moved);
        }

        function test_the_keyboard_comes_with_the_pointer_data() {
            return [{ tag: "it follows the pointer", follows: true, first: false },
                { tag: "a window over this one went, and the pointer came first", follows: false, first: false },
                { tag: "a window over this one went, and the keyboard came first", follows: false, first: true }];
        }
        function test_the_keyboard_comes_with_the_pointer(data) {
            wait(1100);
            asker.keyboardFollows = data.follows;
            other.show();
            other.requestActivate();
            tryCompare(other, "active", true);
            wait(400);
            const come = () => {
                page.Window.window.requestActivate();
                tryCompare(page.Window.window, "active", true);
            };
            mouseMove(chooser, -50, 120);
            if (data.first)
                come();
            mouseMove(chooser, 150, 120);
            verify(!asker.moved);
            for (let x = 160; x <= 180; x += 10)
                mouseMove(chooser, x, 120);
            if (!data.first)
                come();
            compare(asker.moved, data.follows);
            // The hand goes on, and does not rest for long.
            for (let x = 190; x <= 250; x += 10) {
                wait(40);
                mouseMove(chooser, x, 120);
            }
            compare(asker.moved, data.follows);
            tryCompare(hands, "over", true);
            mouseClick(chooser, 250, 120);
            compare(chosen.count, data.follows ? 1 : 0);
            compare(asker.refused, !data.follows);
            for (let x = 240; x >= 220; x -= 10)
                mouseMove(chooser, x, 120);
            verify(asker.moved);
            other.close();
            asker.keyboardFollows = false;
        }

        function test_a_hand_that_moves_while_it_opens() {
            asker.visible = false;
            mouseMove(chooser, -50, 120);
            asker.visible = true;
            for (let x = 200; x <= 250; x += 10)
                mouseMove(chooser, x, 120);
            verify(asker.moved);
        }

        function test_a_key_that_is_let_go_in_a_menu() {
            keyPress(Qt.Key_A);
            asker.busy = true;
            other.show();
            other.requestActivate();
            tryCompare(other, "active", true);
            page.Window.window.requestActivate();
            tryCompare(page.Window.window, "active", true);
            asker.busy = false;
            other.close();
            tryCompare(hands, "over", true);
            keyRelease(Qt.Key_A);
        }

        function test_a_finger_taps_in_two_places() {
            appear(600, 20);
            tryCompare(hands, "over", true);
            const finger = touchEvent(chooser);
            const tap = (x, y) => {
                finger.press(0, chooser, x, y).commit();
                finger.release(0, chooser, x, y).commit();
            };
            for (let i = 0; i < 3; i++)
                tap(250 + i, 120);
            compare(chosen.count, 0);
            verify(asker.refused);
            tap(300, 120);
            compare(chosen.count, 1);
            tap(300, 120);
            compare(chosen.count, 2, "and then goes on as it likes");
        }

        function test_what_is_held_is_in_use() {
            keyPress(Qt.Key_Shift);
            wait(1300);
            verify(!hands.over);
            keyRelease(Qt.Key_Shift);
            mousePress(chooser, 250, 120);
            wait(1300);
            verify(!hands.over);
            mouseRelease(chooser, 250, 120);
            compare(chosen.count, 0);
            tryCompare(hands, "over", true);
            // Let go here, and pressed before this came up.
            keyRelease(Qt.Key_Space);
            verify(!hands.over);
        }

        function test_movement_is_no_use() {
            for (let i = 0; i < 12; i++) {
                wait(100);
                mouseMove(chooser, 20 + i, 20);
            }
            tryCompare(hands, "over", true, 200);
        }

        function test_leaving_at_once() {
            mouseClick(chooser, 250, 120, Qt.RightButton);
            compare(unwanted.count, 1);
            keyClick(Qt.Key_Escape);
            compare(abandoned.count, 1);
        }

        function test_the_whole_screen_has_to_be_drawn() {
            tryCompare(hands, "over", true);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Space);
            compare(chosen.count, 0);
            keyClick(Qt.Key_Right, Qt.ControlModifier);
            keyClick(Qt.Key_A);
            verify(!hands.over, "a letter is meant for something else");
            keyClick(Qt.Key_Return);
            compare(chosen.count, 0);
            tryCompare(hands, "over", true);
            keyClick(Qt.Key_Return);
            compare(chosen.signalArguments[0][0], [200, 112, 400, 225]);
        }

        function test_up_and_return_are_meant_for_a_terminal_data() {
            return [{ tag: "Return", key: Qt.Key_Return }, { tag: "Enter", key: Qt.Key_Enter },
                { tag: "Space", key: Qt.Key_Space }];
        }
        function test_up_and_return_are_meant_for_a_terminal(data) {
            tryCompare(hands, "over", true);
            keyClick(Qt.Key_Up);
            keyClick(data.key);
            compare(chosen.count, 0);
            verify(!hands.over, "it says to wait");
            tryCompare(hands, "over", true);
            keyClick(data.key);
            compare(chosen.count, 1);
        }
    }

    TestCase {
        name: "WhatHyprlandSays"

        function test_open_data() {
            const open = '{    "locked": false}\n';
            return [
                { tag: "open", text: open + '{"closed": "", "screen": "ONE", "windows": []}\n', why: "" },
                { tag: "locked", text: '{"locked": true}\n{"closed": "", "windows": []}', why: "locked" },
                { tag: "locked while one asks", text: '{"locked": true}\n{"closed": "password", "windows": []}', why: "locked" },
                { tag: "locked, and no more", text: '{"locked": true}\nerror', why: "locked" },
                { tag: "a password is asked for", text: open + '{"closed": "password", "windows": []}', why: "password" },
                { tag: "the screens go off", text: open + '{"closed": "dim", "windows": []}', why: "dim" },
                { tag: "a word that is not known", text: open + '{"closed": "other", "windows": []}' },
                { tag: "yes and no", text: open + '{"closed": false, "windows": []}' },
                { tag: "nothing", text: "" },
                { tag: "no lock", text: '\n{"closed": "", "windows": []}' },
                { tag: "another form", text: '{"locked": "false"}\n{"closed": "", "windows": []}' },
                { tag: "an error", text: open + "error: attempt to index a nil value" },
                { tag: "no word on it", text: open + '{"windows": []}' },
                { tag: "no windows", text: open + '{"closed": ""}' },
                { tag: "null", text: "null\nnull" }
            ];
        }
        function test_open(data) {
            compare(PictureRules.read(data.text).closed, data.why ?? "silent");
        }

        function test_windows() {
            const good = { screen: "ONE", used: true, place: [1, 2, 3, 4], around: [0, 0, 0, 0] };
            const text = '{"locked": false}\n' + JSON.stringify({ closed: "", screen: "ONE", windows:
                [good, null, { screen: "ONE", place: [1, 2, 3], around: [0, 0, 0, 0] }, { screen: 4 }] });
            compare(PictureRules.read(text), { closed: "", screen: "ONE", windows: [good] });
        }
    }

    TestCase {
        name: "PartChooser"
        when: windowShown

        function init() {
            mouseMove(chooser, 5, 5);
            chooser.part = null;
            chooser.taken = null;
            chooser.tabbed = -1;
            chooser.forceActiveFocus();
            chosen.clear();
            abandoned.clear();
        }

        function test_drawing() {
            mousePress(chooser, 100, 100);
            mouseMove(chooser, 60, 80);
            verify(!findChild(chooser, "hint").visible);
            compare(findChild(chooser, "size").text, "50 x 25");
            mouseMove(chooser, 20, 40);
            mouseRelease(chooser, 20, 40);
            compare(chosen.count, 1);
            compare(chosen.signalArguments[0][0], [25, 50, 100, 75]);
            compare(chosen.signalArguments[0][1], null, "no window, though it lies over one");
        }

        function test_a_click_takes_a_window() {
            mouseMove(chooser, 250, 120);
            compare(chooser.lit, [250, 125, 125, 63]);
            mouseClick(chooser, 250, 120);
            compare(chosen.signalArguments[0][0], [250, 125, 125, 63]);
            compare(chosen.signalArguments[0][1], page.windows[0]);
            // A hand that shakes draws nothing.
            chosen.clear();
            chooser.part = null;
            mousePress(chooser, 30, 60);
            mouseMove(chooser, 32, 61);
            mouseRelease(chooser, 32, 61);
            compare(chosen.signalArguments[0][0], Parts.ofWindow(page.windows[2], true, 1.25, page.size));
        }

        function test_a_click_beside_all_takes_nothing() {
            mouseClick(chooser, 5, 5);
            compare(chosen.count, 0);
            mouseClick(chooser, 5, 5, Qt.RightButton);
            compare(abandoned.count, 1);
        }

        function test_keys() {
            keyClick(Qt.Key_Right);
            compare(chooser.part, [200, 112, 400, 225]);
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Down, Qt.ControlModifier);
            compare(chooser.part, [210, 113, 400, 225]);
            keyClick(Qt.Key_Left, Qt.ShiftModifier);
            keyClick(Qt.Key_Up, Qt.ShiftModifier | Qt.ControlModifier);
            compare(chooser.part, [210, 113, 390, 224]);
            keyClick(Qt.Key_Return);
            compare(chosen.signalArguments[0][0], [210, 113, 390, 224]);
            keyClick(Qt.Key_Escape);
            compare(abandoned.count, 1);
        }

        function test_tab_goes_through_the_windows() {
            const parts = [0, 2, 3].map(index => Parts.ofWindow(page.windows[index], true, 1.25, page.size));
            for (const part of parts.concat([parts[0]])) {
                keyClick(Qt.Key_Tab);
                compare(chooser.part, part);
            }
            keyClick(Qt.Key_Backtab);
            compare(chooser.part, parts[2]);
            keyClick(Qt.Key_Return);
            compare(chosen.signalArguments[0][1], page.windows[3]);
            // Moved with the arrows it is a part like any other.
            keyClick(Qt.Key_Left);
            keyClick(Qt.Key_Return);
            compare(chosen.signalArguments[1][1], null);
        }

        function test_return_alone_takes_the_screen() {
            keyClick(Qt.Key_Return);
            compare(chosen.signalArguments[0][0], [0, 0, 800, 450]);
        }
    }
}
