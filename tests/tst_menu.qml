// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit

Item {
    id: scene
    width: 500
    height: 400

    property list<string> log: []

    component Choice: MenuItem { onTriggered: scene.log.push(text) }
    Component { id: choice; Choice {} }

    Menu {
        id: menu
        x: 20
        y: 20
        width: implicitWidth
        height: implicitHeight
        onCloseRequested: scene.log.push("close")

        Choice { text: "Open"; keys: "Enter" }
        Choice { text: "Rename"; enabled: false }
        MenuItem { line: true }
        Choice { text: "Sort by name"; checked: true }
        Choice { text: "Sort by date" }
    }

    Menu { id: empty }
    Component {
        id: own
        Choice {
            text: "Own"
            stays: true
            more: true
            sign: Component {
                Rectangle {
                    objectName: "picture"
                    property real size
                    property PixelGrid pixels
                    property color ink
                }
            }
            onMoreRequested: scene.log.push("more")
        }
    }
    SignalSpy { id: sides; target: menu; signalName: "sideRequested" }
    SignalSpy { id: named; target: menu; signalName: "nameRequested" }
    Component { id: back; Choice { text: "< Back"; back: true; stays: true } }

    TestCase {
        name: "Menu"
        when: windowShown

        function init() {
            menu.current = -1;
            menu.hanging = false;
            menu.namesFirst = false;
            menu.pixels.ratio = 1;
            scene.log = [];
            sides.clear();
            named.clear();
            menu.forceActiveFocus();
        }

        function cleanup() {
            Theme.fontSize = 14;
            Theme.paper = "#fafafa";
        }

        function test_outline() {
            const outline = findChild(menu, "outline");
            menu.hanging = true;
            compare(outline.y, -1, "the bar's line is the top one");
            Theme.paper = "#151916";
            compare(outline.y, 0, "under a dark bar the menu has its own");
        }

        // Where lines come and go while a menu is open, the highlight stays with the one that it was on.
        function test_the_highlight_follows_a_tag() {
            const old = Array.from(menu.items);
            const make = text => own.createObject(menu, { text: text, tag: text, more: false });
            const a = make("a"), b = make("b"), c = make("c");
            menu.items = [a, b];
            menu.current = 1;
            menu.items = [c, a, b];
            tryCompare(menu, "current", 2);
            // The same items, which say other things.
            a.tag = "b";
            b.tag = "a";
            tryCompare(menu, "current", 1);
            menu.items = [c, b];
            wait(0);
            compare(menu.current, -1, "gone");
            menu.items = [c, a];
            wait(0);
            compare(menu.current, -1, "and not taken up again by another");
            menu.current = 1;
            menu.reset();
            menu.items = [a, c];
            wait(0);
            compare(menu.current, -1, "nothing is kept of a menu that is opened anew");
            menu.items = old;
            for (const item of [a, b, c])
                item.destroy();
        }

        function test_widest() {
            const long = own.createObject(menu, { text: "A name that is far too long for any menu", keys: "Enter", more: false });
            const items = Array.from(menu.items), wide = menu.implicitWidth;
            menu.items = [items[0], long];
            verify(menu.implicitWidth > 260);
            menu.maximumWidth = 260;
            compare(menu.implicitWidth, 260);
            waitForPolish(menu.Window.window);
            const row = findChild(menu, "row1"), labels = Array.from(row.children).filter(item => item.text !== undefined);
            const name = labels.find(label => label.text === long.text), keys = labels.find(label => label.text === "Enter");
            verify(name.truncated, "a long name is cut short");
            verify(name.x + name.width < keys.x, "and leaves room for the keys");
            verify(!Array.from(findChild(menu, "row0").children).some(item => item.truncated === true));
            menu.items = items;
            menu.maximumWidth = Infinity;
            compare(menu.implicitWidth, wide);
            long.destroy();
        }

        function test_width_follows_the_font() {
            const before = menu.width;
            Theme.fontSize = 20;
            verify(menu.width > before * 1.2, menu.width + " after " + before);
        }

        function test_a_font_size_of_its_own() {
            const width = menu.width, height = menu.height;
            menu.fontSize = 20;
            verify(menu.width > width * 1.2 && menu.height > height, "as in a bar with large text");
            menu.fontSize = Qt.binding(() => Theme.fontSize);
            compare(menu.height, height);
        }

        function rowMiddle(index: int): real {
            const row = findChild(menu, "row" + index);
            return row.y + row.height / 2;
        }

        function test_sides() {
            keyClick(Qt.Key_Right);
            compare(sides.count, 0, "only in a menu bar");
            menu.hanging = true;
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Left);
            compare(sides.signalArguments.map(found => found[0]), [1, -1]);
        }

        function sidesAsked(): string {
            return sides.signalArguments.map(found => found[0]).join();
        }

        function test_vi_keys() {
            keyClick(Qt.Key_J);
            keyClick(Qt.Key_J);
            compare(menu.current, 3, "j goes down");
            keyClick(Qt.Key_K);
            compare(menu.current, 0, "k goes up");
            keyClick(Qt.Key_L);
            keyClick(Qt.Key_H);
            compare(sidesAsked(), "", "only in a menu bar");
            menu.hanging = true;
            keyClick(Qt.Key_L);
            keyClick(Qt.Key_H);
            compare(sidesAsked(), "1,-1");
            keyClick("J", Qt.NoModifier);
            compare(menu.current, 3, "by the letter, so also with Caps Lock");
        }

        function test_vi_keys_with_shift_are_letters() {
            const before = Array.from(menu.items);
            const own = ["Help", "Jobs", "Keys", "Lock"].map(text => choice.createObject(menu, { text: text }));
            menu.items = own;
            menu.hanging = true;
            for (const [key, place] of [[Qt.Key_H, 0], [Qt.Key_J, 1], [Qt.Key_K, 2], [Qt.Key_L, 3]]) {
                keyClick(key, Qt.ShiftModifier);
                compare(menu.current, place, own[place].text);
            }
            compare(sidesAsked(), "");
            menu.items = before;
            own.forEach(item => item.destroy());
        }

        function test_into_and_out_of_what_is_under_an_item() {
            const item = own.createObject(menu), line = back.createObject(menu), before = Array.from(menu.items);
            menu.items = [item].concat(before);
            menu.hanging = true;
            menu.current = 0;
            keyClick(Qt.Key_L);
            compare(scene.log.join(), "more", "l opens it");
            menu.items = [line].concat(before);
            keyClick(Qt.Key_H);
            keyClick(Qt.Key_Left);
            compare(scene.log.join(), "more,< Back,< Back", "h and Left lead back");
            compare(sidesAsked(), "", "and do not go to the menu beside");
            keyClick(Qt.Key_L);
            compare(sidesAsked(), "1", "l on a plain item does");
            menu.hanging = false;
            keyClick(Qt.Key_H);
            compare(scene.log.length, 4, "outside a bar too");
            menu.items = before;
            item.destroy();
            line.destroy();
        }

        function test_letters_for_the_menus_until_moved_into_one_data() {
            return [{ tag: "j", key: Qt.Key_J }, { tag: "k", key: Qt.Key_K }, { tag: "Down", key: Qt.Key_Down },
                { tag: "Up", key: Qt.Key_Up }, { tag: "Home", key: Qt.Key_Home }, { tag: "End", key: Qt.Key_End }];
        }

        function test_letters_for_the_menus_until_moved_into_one(row) {
            menu.hanging = true;
            menu.namesFirst = true;
            keyClick(Qt.Key_S);
            keyClick(Qt.Key_J, Qt.ShiftModifier);
            keyClick(Qt.Key_H, Qt.ShiftModifier);
            keyClick(Qt.Key_L, Qt.ShiftModifier);
            keyClick(Qt.Key_L);
            keyClick(Qt.Key_H);
            compare(named.signalArguments.map(found => found[0]).join(), "s,j,h,l");
            compare(sidesAsked(), "1,-1", "h and l go beside");
            compare(menu.current, -1);
            keyClick(row.key);
            verify(!menu.namesFirst);
            const at = menu.current;
            keyClick(Qt.Key_S);
            compare(named.count, 4, "letters are for items now");
            verify(menu.current !== at && menu.items[menu.current].text.startsWith("S"));
        }

        function test_a_click_moves_into_the_menu() {
            menu.namesFirst = true;
            mousePress(menu, 50, rowMiddle(0));
            mouseMove(menu, 50, menu.height + 40);
            mouseRelease(menu, 50, menu.height + 40);
            verify(!menu.namesFirst);
            menu.namesFirst = true;
            menu.reset();
            verify(!menu.namesFirst, "nor is it left for the next time");
        }

        function test_left_out() {
            const height = menu.implicitHeight, item = menu.items[3];
            item.present = false;
            verify(menu.implicitHeight < height);
            verify(!findChild(menu, "row3").visible);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Down);
            compare(menu.current, 4, "the keys pass over it");
            item.present = true;
            compare(menu.implicitHeight, height);
        }

        function test_heading() {
            const item = menu.items[0];
            item.heading = true;
            mouseClick(menu, 50, rowMiddle(0));
            compare(scene.log.length, 0, "it cannot be chosen");
            keyClick(Qt.Key_Home);
            compare(menu.current, 3, "the keys pass over it");
            item.heading = false;
        }

        // Lines that come or go move others under a pointer that lies still. A click then only shows which it is on.
        function test_lines_that_move_under_the_pointer() {
            const old = Array.from(menu.items);
            const make = text => own.createObject(menu, { text: text, tag: text, more: false });
            const a = make("a"), b = make("b"), c = make("c");
            for (const tagged of [true, false]) {
                if (!tagged)
                    a.tag = b.tag = c.tag = "";
                menu.items = [a, b, c];
                mouseMove(menu, 50, rowMiddle(0));
                mouseMove(menu, 50, rowMiddle(1));
                compare(menu.current, 1);
                scene.log = [];
                menu.items = [b, c];
                wait(300);
                mouseClick(menu, 50, rowMiddle(1));
                compare(scene.log.length, 0, "not the line that has come under the pointer");
                compare(menu.current, 1);
                mouseClick(menu, 50, rowMiddle(1));
                compare(scene.log.join(), "c", "the next click chooses it");
                // A pointer that has moved since was aimed anew.
                scene.log = [];
                menu.items = [a, b, c];
                wait(0);
                mouseMove(menu, 60, rowMiddle(2));
                mouseClick(menu, 60, rowMiddle(2));
                compare(scene.log.join(), "c");
                // What only says other things does not move.
                scene.log = [];
                if (tagged) {
                    c.text = "c, 90%";
                    mouseClick(menu, 60, rowMiddle(2));
                    compare(scene.log.join(), "c, 90%");
                    c.text = "c";
                }
            }
            menu.items = old;
            for (const item of [a, b, c])
                item.destroy();
        }

        // A hand that presses a button moves the mouse a little, which does not aim it anew.
        function test_a_shaking_hand_after_lines_moved() {
            const old = Array.from(menu.items);
            const make = text => own.createObject(menu, { text: text, tag: text, more: false });
            const a = make("a"), b = make("b"), c = make("c"), d = make("d");
            const far = Qt.styleHints.startDragDistance;
            const start = () => {
                menu.reset();
                menu.items = [a, b, c];
                wait(0);
                mouseMove(menu, 50, rowMiddle(0));
                mouseMove(menu, 50, rowMiddle(1));
                compare(menu.current, 1);
                scene.log = [];
            };
            start();
            menu.items = [d, a, b, c];
            wait(0);
            mouseMove(menu, 51, rowMiddle(1));
            mouseClick(menu, 51, rowMiddle(1));
            compare(scene.log.length, 0, "one pixel and a click at once");
            // Many small moves that add up are a move.
            start();
            menu.items = [d, a, b, c];
            wait(0);
            for (let step = 1; step <= far; step++)
                mouseMove(menu, 50 + step, rowMiddle(1));
            compare(menu.current, 1);
            mouseClick(menu, 50 + far, rowMiddle(1));
            compare(scene.log.join(), "a");
            // Lines that come during a press.
            start();
            mousePress(menu, 50, rowMiddle(1));
            menu.items = [d, a, b, c];
            wait(0);
            mouseRelease(menu, 50, rowMiddle(1));
            compare(scene.log.length, 0, "not the line that has come under the pointer");
            start();
            mousePress(menu, 50, rowMiddle(1));
            menu.items = [a, b, c, d];
            wait(0);
            mouseRelease(menu, 50, rowMiddle(1));
            compare(scene.log.join(), "b", "what moved below is nothing to the line pressed");
            start();
            mousePress(menu, 50, rowMiddle(0));
            menu.items = [d, a, b, c];
            wait(0);
            mouseMove(menu, 50, rowMiddle(3));
            mouseRelease(menu, 50, rowMiddle(3));
            compare(scene.log.length, 0, "nor one dragged to, when lines moved meanwhile");
            // The same items, which are told to be other lines.
            start();
            mousePress(menu, 50, rowMiddle(1));
            for (const [item, text] of [[a, "d"], [b, "a"], [c, "b"]])
                item.text = item.tag = text;
            wait(0);
            mouseRelease(menu, 50, rowMiddle(1));
            compare(scene.log.length, 0, "not the line that the item now is");
            for (const [item, text] of [[a, "a"], [b, "b"], [c, "c"]])
                item.text = item.tag = text;
            // A press that is dragged chooses where it is let go.
            start();
            mousePress(menu, 50, rowMiddle(0));
            mouseMove(menu, 50, rowMiddle(2));
            mouseRelease(menu, 50, rowMiddle(2));
            compare(scene.log.join(), "c");
            start();
            menu.items = [d, a, b, c];
            wait(0);
            mousePress(menu, 50, rowMiddle(1));
            mouseMove(menu, 50, rowMiddle(3));
            mouseRelease(menu, 50, rowMiddle(3));
            compare(scene.log.join(), "c", "also a press on a line that had moved");
            // The wheel shows that the lines have been looked at.
            start();
            menu.items = [d, a, b, c];
            wait(0);
            mouseWheel(menu, 50, rowMiddle(1), 0, -120);
            mouseClick(menu, 50, rowMiddle(1));
            compare(scene.log.join(), "a");
            menu.items = old;
            for (const item of [a, b, c, d])
                item.destroy();
        }

        // Another page, or a menu that is opened anew: its lines are not ones that have moved.
        function test_lines_that_come_as_the_menu_begins_anew() {
            const old = Array.from(menu.items);
            const make = text => own.createObject(menu, { text: text, tag: text, more: false });
            const a = make("a"), b = make("b"), c = make("c");
            menu.items = [a, b];
            wait(0);
            mouseMove(menu, 50, rowMiddle(1));
            scene.log = [];
            menu.reset();
            menu.items = [c, a, b];
            wait(0);
            mouseClick(menu, 50, rowMiddle(1));
            compare(scene.log.join(), "a");
            menu.items = old;
            for (const item of [a, b, c])
                item.destroy();
        }

        function test_click_closes_first() {
            mouseClick(menu, 50, rowMiddle(3));
            compare(scene.log.join(), "close,Sort by name");
        }

        function test_not_chosen_data() {
            return [{ tag: "line", index: 2 }, { tag: "disabled", index: 1 }];
        }

        function test_not_chosen(row) {
            mouseClick(menu, 50, rowMiddle(row.index));
            compare(scene.log.length, 0);
            compare(menu.current, -1);
        }

        function test_keys_are_paler_than_the_names() {
            const keys = findChild(findChild(menu, "row0"), "keys");
            compare(keys.text, "Enter");
            compare(keys.color, Theme.dim);
            verify(Theme.dim !== Theme.ink);
            menu.current = 0;
            compare(keys.color, Theme.accentInk, "on the marked line they go with the name");
        }

        // Two names that are alike are told apart by their ends, however little room there is.
        function test_a_long_name_keeps_its_end() {
            const before = Array.from(menu.items), long = "M".repeat(60);
            const item = choice.createObject(menu, { keepsEnd: true });
            menu.items = [item];
            menu.maximumWidth = 240;
            const seen = end => {
                item.text = long + end;
                waitForRendering(menu);
                return grabImage(menu);
            };
            const alike = seen(" (00:01)").equals(seen(" (00:02)"));
            menu.maximumWidth = Infinity;
            menu.items = before;
            item.destroy();
            verify(!alike, "the two lines look the same");
        }

        function test_a_picture_beside_the_mark() {
            const item = own.createObject(menu, { checked: true }), before = Array.from(menu.items);
            menu.items = [item].concat(before);
            const row = findChild(menu, "row0"), picture = findChild(row, "picture").parent;
            const label = text => Array.from(row.children).find(one => one.text === text);
            compare([picture.x, label("Own").x], [9, 9 + menu.signSize + 8], "the picture is where the mark would be");
            menu.marksBesideSigns = true;
            verify(picture.x >= label("*").x + label("*").width, "the picture stands after the mark");
            compare(label("Own").x, picture.x + menu.signSize + 8);
            menu.marksBesideSigns = false;
            menu.items = before;
            item.destroy();
        }

        function test_a_menu_of_its_own() {
            const item = own.createObject(menu), before = Array.from(menu.items), width = menu.width;
            menu.items = [item].concat(before);
            compare(menu.current, -1);
            const row = findChild(menu, "row0");
            mouseClick(row, 20, 5, Qt.RightButton);
            compare(scene.log.join(), "more");
            mouseClick(findChild(menu, "row1"), 20, 5, Qt.RightButton);
            compare(scene.log.join(), "more", "the others have none");
            menu.current = 0;
            keyClick(Qt.Key_Right);
            compare(scene.log.join(), "more,more");
            mouseClick(row, 20, 5);
            compare(scene.log.join(), "more,more,Own", "it stays open");
            verify(findChild(row, "picture").ink === Theme.accentInk, "its picture goes with the text");
            menu.current = -1;
            compare(findChild(row, "keys").color, Theme.ink, "the sign of more is no key");
            menu.current = 0;
            menu.items = before;
            compare(menu.current, -1, "another item is in that place");
            item.destroy();
        }

        function test_drag_to_item() {
            mousePress(menu, 50, rowMiddle(0));
            mouseMove(menu, 50, rowMiddle(4));
            compare(menu.current, 4);
            mouseRelease(menu, 50, rowMiddle(4));
            compare(scene.log.join(), "close,Sort by date");
        }

        function test_release_outside() {
            mousePress(menu, 50, rowMiddle(0));
            mouseMove(menu, 50, menu.height + 40);
            mouseRelease(menu, 50, menu.height + 40);
            compare(scene.log.length, 0);
        }

        function test_arrows() {
            const seen = [];
            for (let i = 0; i < 4; i++) {
                keyClick(Qt.Key_Down);
                seen.push(menu.current);
            }
            compare(seen.join(), "0,3,4,0");
            keyClick(Qt.Key_Up);
            compare(menu.current, 4);
            keyClick(Qt.Key_Home);
            compare(menu.current, 0);
            keyClick(Qt.Key_End);
            compare(menu.current, 4);
            keyClick(Qt.Key_Return);
            compare(scene.log.join(), "close,Sort by date");
        }

        // One that has less height than it asks for, as on a low screen.
        function test_scrolls() {
            const view = findChild(menu, "view"), whole = menu.implicitHeight, last = menu.items.length - 1;
            const rowTop = index => findChild(menu, "row" + index).mapToItem(menu, 0, 0).y;
            const inView = index => rowTop(index) >= 0 && rowTop(index) + findChild(menu, "row" + index).height <= menu.height;
            verify(!view.interactive, "not while all of it is seen");
            menu.height = 75;
            verify(!inView(last));
            keyClick(Qt.Key_End);
            verify(inView(last), "the keys bring the last one");
            keyClick(Qt.Key_Home);
            verify(inView(0), "and the first");
            for (let i = 0; i < 3; i++) {
                keyClick(Qt.Key_Down);
                verify(inView(menu.current), "each that is reached");
            }
            menu.reset();
            compare(view.contentY, 0);
            compare(menu.current, -1);
            mouseWheel(menu, 50, 30, 0, -1200);
            tryVerify(() => view.atYEnd && !view.moving, 3000, "the wheel goes to the end");
            mouseClick(menu, 50, rowTop(last) + 5);
            compare(scene.log.join(), "close,Sort by date", "a click finds what is seen there");
            compare(menu.implicitHeight, whole, "it asks for the same all along");
            menu.height = Qt.binding(() => menu.implicitHeight);
            compare(view.contentY, 0, "with room for all of it none is left out");
        }

        function test_keys_lead_over_a_still_mouse() {
            const last = menu.items.length - 1;
            menu.height = 75;
            mouseMove(menu, 50, 30);
            keyClick(Qt.Key_End);
            // A screen tells again where the mouse is when something moves below it.
            mouseMove(menu, 50, 30);
            compare(menu.current, last);
            mouseMove(menu, 50, 24);
            verify(menu.current !== last, "until it is moved");
            menu.height = Qt.binding(() => menu.implicitHeight);
        }

        function test_up_starts_at_the_end() {
            keyClick(Qt.Key_Up);
            compare(menu.current, 4);
        }

        function test_letters() {
            keyClick(Qt.Key_S);
            compare(menu.current, 3);
            keyClick(Qt.Key_S);
            compare(menu.current, 4);
            keyClick(Qt.Key_R);
            compare(menu.current, 4);
        }

        function test_escape_and_nothing_chosen() {
            keyClick(Qt.Key_Return);
            compare(scene.log.length, 0);
            keyClick(Qt.Key_Escape);
            compare(scene.log.join(), "close");
        }

        function test_empty() {
            empty.seek(0, 1, null);
            compare(empty.current, -1);
            verify(empty.implicitHeight > 0);
        }

        function test_whole_pixels_data() {
            return [{ tag: "1", ratio: 1 }, { tag: "1.25", ratio: 1.25 }, { tag: "1.5", ratio: 1.5 }, { tag: "2", ratio: 2 }];
        }

        function test_whole_pixels(row) {
            menu.pixels.ratio = row.ratio;
            for (const length of [menu.implicitWidth, menu.implicitHeight, ...menu.tops])
                fuzzyCompare(length * row.ratio, Math.round(length * row.ratio), 1e-6);
        }
    }
}
