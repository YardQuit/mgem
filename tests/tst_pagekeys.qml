// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Files
import Mgem.Notices
import Mgem.Picker
import Mgem.Settings
import Mgem.Toolkit
import "../qml/Mgem/Toolkit/Places.js" as Places
import "../qml/Mgem/Launcher" as Launchers
import "../qml/Mgem/Layout" as Layouts
import "../qml/Mgem/Picker" as Pickers

Item {
    id: scene
    width: 800
    height: 1200

    readonly property var names: Array.from({ length: 40 }, (_, n) => "item" + n)

    Flickable {
        id: outer
        width: 300
        height: 200
        contentWidth: width
        contentHeight: 1000

        Column {
            id: column
            width: 300
            Repeater {
                id: stops
                model: 20
                Item {
                    width: 300
                    height: 50
                    activeFocusOnTab: true
                }
            }
        }
    }

    Flickable {
        id: inner
        parent: column
        width: 300
        height: 100
        contentHeight: 150
    }

    PickList {
        id: picks
        y: 200
        width: 300
        height: 10 * rowHeight
        items: scene.names.map(name => ({ name: name, value: name }))
    }

    ListPanel {
        id: panel
        x: 300
        width: 400
        height: 500
        items: picks.items
    }

    FileGrid {
        id: files
        y: 500
        width: 480
        height: 300
        items: scene.names.map(name => ({ uri: "file:///tmp/" + name, name: name, folder: false, icon: "text-x-generic",
            emblem: "" }))
    }

    Layouts.LayoutList {
        id: layouts
        y: 800
        width: 300
        height: 260
        layouts: scene.names.map(name => ({ name: name, widths: [50, 50] }))
        chosen: "item0"
        onPicked: name => chosen = name
    }

    Launchers.ProgramFinder {
        id: finder
        x: 300
        y: 800
        width: 400
        rows: 4
        programs: scene.names.map(name => ({ value: name, name: name, detail: "", words: "", icon: "", picture: "" }))
    }

    TestCase {
        name: "PageKeys"
        when: windowShown

        readonly property real line: 20

        function test_the_keys() {
            compare([PageKeys.way(Qt.Key_PageDown, Qt.NoModifier), PageKeys.way(Qt.Key_PageUp, Qt.NoModifier)], [1, -1]);
            compare(PageKeys.way(Qt.Key_PageDown, Qt.KeypadModifier), 1);
            for (const held of [Qt.ShiftModifier, Qt.ControlModifier, Qt.AltModifier, Qt.MetaModifier])
                compare(PageKeys.way(Qt.Key_PageDown, held), 0, held);
            compare(PageKeys.way(Qt.Key_Down, Qt.NoModifier), 0);
        }

        function init() {
            outer.contentY = 0;
            inner.contentY = 0;
            scene.forceActiveFocus();
        }

        function test_a_page_is_what_is_seen_less_one_line_and_stops_at_the_ends() {
            PageKeys.turn(null, scene, outer, 1, line);
            compare(outer.contentY, 180);
            PageKeys.turn(null, scene, outer, -1, line);
            compare(outer.contentY, 0);
            PageKeys.turn(null, scene, outer, -1, line);
            compare(outer.contentY, 0);
            for (let i = 0; i < 12; i++)
                PageKeys.turn(null, scene, outer, 1, line);
            compare(outer.contentY, 800);
        }

        function test_what_is_nearest_around_the_keyboard_goes_first() {
            inner.contentItem.forceActiveFocus();
            PageKeys.turn(inner.contentItem, scene, outer, 1, line);
            compare([inner.contentY, outer.contentY], [50, 0]);
            PageKeys.turn(inner.contentItem, scene, outer, 1, line);
            compare([inner.contentY, outer.contentY], [50, 180], "at its end the one around it goes on");
        }

        function test_the_keyboard_does_not_stay_out_of_sight() {
            const first = stops.itemAt(0);
            first.forceActiveFocus();
            PageKeys.turn(first, scene, outer, 1, line);
            const now = first.Window.activeFocusItem;
            verify(now !== first);
            const top = Places.topIn(now, outer.contentItem) - outer.contentY;
            verify(top >= 0 && top + now.height <= outer.height, "at " + top);
            compare(outer.contentY, 180, "and nothing moves again for that");
        }

        function test_a_list_selects_a_page_further() {
            picks.currentIndex = -1;
            picks.forceActiveFocus();
            PageKeys.turn(picks, scene, outer, 1, line);
            compare([picks.currentIndex, outer.contentY], [9, 0]);
            PageKeys.turn(picks, scene, outer, 1, line);
            compare(picks.currentIndex, 18);
            const top = picks.currentItem.y - picks.contentY;
            verify(top >= 0 && top + picks.rowHeight <= picks.height + 0.5, "it is in view, at " + top);
            picks.page(-1);
            compare(picks.currentIndex, 9);
            for (let i = 0; i < 9; i++)
                picks.page(1);
            compare([picks.currentIndex, picks.page(1)], [39, false]);
        }

        function test_from_elsewhere_in_a_panel_its_list_goes() {
            panel.takeFocus();
            const list = findChild(panel, "list");
            list.currentIndex = -1;
            verify(panel.page(1));
            verify(list.currentIndex > 0);
        }

        function test_files() {
            files.forceActiveFocus();
            files.currentIndex = 0;
            const rows = Math.max(1, Math.floor(files.height / files.cellHeight) - 1);
            verify(files.page(1));
            compare(files.currentIndex, rows * files.columns);
            keyClick(Qt.Key_PageUp);
            compare(files.currentIndex, 0);
        }

        function test_layouts() {
            layouts.chosen = "item0";
            verify(layouts.page(1));
            const at = Number(layouts.chosen.slice(4));
            verify(at > 1 && at < 6, at);
            verify(layouts.page(-1));
            compare([layouts.chosen, layouts.page(-1)], ["item0", false]);
        }

        function test_in_the_box_of_a_program_finder() {
            const box = findChild(finder, "entry"), list = findChild(finder, "list");
            box.takeFocus();
            box.text = "";
            tryCompare(list, "count", 40);
            list.currentIndex = 0;
            keyClick(Qt.Key_PageDown);
            compare(list.currentIndex, 3);
            keyClick(Qt.Key_PageUp);
            compare(list.currentIndex, 0);
        }
    }

    Pickers.ColourGrid {
        id: colours
        y: 1100
        width: 4 * cellWidth
        height: 2 * cellHeight
        colours: Array.from({ length: 20 }, (_, n) => ({ colour: "#0000" + (10 + n), name: "" }))
        chosen: "#000010"
        onPicked: colour => chosen = colour
    }

    TestCase {
        name: "PageKeysColours"
        when: windowShown

        function test_colours() {
            verify(colours.page(1));
            compare(colours.chosen, "#000014");
        }
    }

    NoticesView {
        id: notices
        x: 800
        width: 800
        height: 560
        notices: Array.from({ length: 40 }, (_, n) => NoticeRules.notice({ id: n + 1, rev: 0, time: 1e12, app: "",
            name: "Mail", title: "Letter", text: "", critical: false, unread: true, wait: 7, icon: "", picture: "",
            themed: false, actions: [] }))
    }

    TestCase {
        name: "PageKeysNotices"
        when: windowShown

        function test_the_list_of_notices() {
            const order = notices.lines.filter(line => line.notice).map(line => line.notice.id);
            notices.chosen = order[0];
            verify(notices.page(1));
            const at = order.indexOf(notices.chosen);
            verify(at > 3 && at < 20, at);
            verify(notices.page(-1));
            compare([notices.chosen, notices.page(-1)], [order[0], false]);
        }
    }
}
