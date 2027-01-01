// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Settings
import Mgem.Layout

TestCase {
    id: test
    name: "Layout"
    when: windowShown
    width: 640
    height: 480
    visible: true

    property var layout: ({ name: "One", widths: [40, 25, 35] })
    readonly property var saved: layout.widths
    // What is shown while something is changed, as its widths.
    readonly property var tried: trying?.widths ?? null
    property var trying: null
    property var asked: []
    property int programAsked: 0
    property var turned: []

    // As the window does it.
    function take(next) {
        asked = asked.concat([next.widths]);
        layout = next;
        trying = null;
    }

    WidthsEditor {
        id: editor
        width: 600
        height: 200
        layout: test.trying ?? test.layout
        onTried: layout => test.trying = layout
        onWanted: layout => test.take(layout)
        programs: [{ name: "Mail", icon: "folder" }, null, { name: "gone", icon: "", missing: true }]
        onPicked: window => chosen = window
        onAsked: test.programAsked += 1
        onTurned: (window, front) => test.turned = test.turned.concat([[window, front]])
    }
    WidthsRow {
        id: row
        y: 220
        width: 600
        layout: test.layout
        shown: test.trying ?? layout
        chosen: editor.chosen
        onTried: layout => test.trying = layout
        onWanted: layout => test.take(layout)
    }
    LayoutList {
        id: list
        y: 400
        width: 200
        height: 80
        layouts: [{ name: "One", widths: [100] },
            { name: "Two\u202e", widths: [50, 50], below: [[], [{ height: 40 }]] }]
        onPicked: name => chosen = name
    }

    LayoutDraft { id: draft }

    function init() {
        draft.drop();
        draft.stored = { name: "One", widths: [50, 50] };
        layout = { name: "One", widths: [40, 25, 35] };
        editor.chosen = 0;
        editor.stacks = [];
        turned = [];
        programAsked = 0;
        trying = null;
        asked = [];
    }

    function box(place) {
        return findChild(findChild(row, "width" + place), "input");
    }

    function type(text) {
        for (const letter of text)
            keyClick(letter);
    }

    function test_changes_are_a_draft() {
        verify(!draft.changed);
        draft.change(StripLayouts.edited(draft.layout, [60, 40]));
        verify(draft.changed);
        compare(draft.layout.widths, [60, 40]);
        compare(draft.stored.widths, [50, 50]);
        compare(draft.elsewhere, "");
        draft.change(StripLayouts.edited(draft.layout, [50, 50]));
        verify(!draft.changed, "what is made as it was is no change");
        draft.change(StripLayouts.given(draft.layout, 0, "a"));
        draft.drop();
        compare(draft.layout, { name: "One", widths: [50, 50] });
    }

    function test_a_layout_with_changes_is_changed_elsewhere() {
        draft.stored = { name: "One", widths: [30, 70] };
        compare(draft.layout.widths, [30, 70], "without changes it follows");
        draft.change(StripLayouts.edited(draft.layout, [60, 40]));
        draft.stored = { name: "One", widths: [20, 80] };
        compare(draft.layout.widths, [60, 40], "the changes stay");
        verify(/changed elsewhere/.test(draft.elsewhere));
        draft.change(StripLayouts.edited(draft.layout, [65, 35]));
        verify(/changed elsewhere/.test(draft.elsewhere), "also after another change");
        draft.stored = null;
        verify(/deleted elsewhere/.test(draft.elsewhere));
        compare(draft.layout.widths, [65, 35]);
        draft.stored = { name: "One", widths: [65, 35] };
        verify(!draft.changed, "the same was saved, here or there");
        compare(draft.elsewhere, "");
    }

    function test_a_border_is_saved_when_it_is_let_go() {
        const grip = findChild(editor, "grip0");
        mousePress(grip, 6, 20);
        mouseMove(grip, 36, 20);
        compare(tried, [45, 20, 35]);
        compare(box(0).text, "45", "the numbers follow");
        // The grip has moved along, so this is a new place on the screen.
        mouseMove(grip, 36, 20);
        compare(tried, [50, 15, 35]);
        compare(asked.length, 0);
        mouseRelease(grip, 6, 20);
        compare(asked, [[50, 15, 35]]);
    }

    function test_a_number_is_taken_on_demand() {
        box(0).forceActiveFocus();
        keyClick(Qt.Key_A, Qt.ControlModifier);
        type("55");
        compare(asked.length, 0);
        row.settle();
        compare(asked, [[55, 10, 35]]);
        row.settle();
        compare(asked.length, 1, "with nothing typed nothing is done");
    }

    function test_a_click_on_a_border_changes_nothing() {
        const grip = findChild(editor, "grip1");
        mouseClick(grip);
        compare(saved, [40, 25, 35]);
        verify(grip.activeFocus);
        keyClick(Qt.Key_Left);
        compare(saved, [40, 24, 36]);
    }

    function test_numbers() {
        box(0).forceActiveFocus();
        box(0).selectAll();
        type("60");
        compare(tried, [60, 5, 35]);
        compare(box(0).text, "60");
        compare(box(1).text, "5", "the others follow");
        verify(row.undo());
        compare(box(0).text, "40");
        compare(box(1).text, "25");
        verify(!row.undo());
        compare(asked.length, 0);

        box(2).forceActiveFocus();
        box(2).selectAll();
        type("999");
        keyClick(Qt.Key_Return);
        compare(saved, [5, 5, 90]);
        compare(box(2).text, "90", "the nearest that can be");

        box(1).forceActiveFocus();
        box(1).selectAll();
        type("a");
        compare(trying, null);
        editor.forceActiveFocus();
        compare(saved, [5, 5, 90]);
        compare(box(1).text, "5", "what is no number goes");
    }

    function test_a_place_is_chosen() {
        compare(findChild(editor, "name0").text, "Mail");
        compare(findChild(editor, "name1").text, "");
        mouseClick(editor, 500, 20);
        compare(editor.chosen, 2);
        for (const place of [1, 0, 0]) {
            keyClick(Qt.Key_Left);
            compare(editor.chosen, place);
        }
        keyClick(Qt.Key_Right);
        compare(editor.chosen, 1);
        compare(asked.length, 0, "no width is changed");
        keyClick(Qt.Key_Return);
        compare(programAsked, 1);
    }

    // 1, 2a above 2b, and 3.
    function splitLayout() {
        layout = { name: "One", widths: [40, 25, 35], below: [[], [{ height: 40, program: "b" }], []] };
    }

    function test_a_level_border() {
        splitLayout();
        const grip = findChild(editor, "level0");
        mousePress(grip, 10, 6);
        mouseMove(grip, 10, 26);
        compare(trying.below, [[], [{ height: 30, program: "b" }], []]);
        compare(asked.length, 0);
        mouseRelease(grip, 10, 6);
        compare(layout.below, [[], [{ height: 30, program: "b" }], []]);
        compare(asked.length, 1);
        keyClick(Qt.Key_Left);
        compare(asked.length, 1, "the arrows along the border do nothing");
        keyClick(Qt.Key_Up);
        compare(layout.below[1][0].height, 31);
        for (let step = 0; step < 60; step++)
            keyClick(Qt.Key_Down);
        compare(layout.below[1][0].height, 15, "no window is lower");
        compare(saved, [40, 25, 35]);
    }

    function test_an_upright_border_keeps_the_heights() {
        splitLayout();
        findChild(editor, "grip1").forceActiveFocus();
        keyClick(Qt.Key_Right);
        compare(layout.widths, [40, 26, 34]);
        compare(layout.below, [[], [{ height: 40, program: "b" }], []]);
    }

    function test_windows_above_each_other_are_chosen() {
        splitLayout();
        mouseClick(editor, 300, 180);
        compare(editor.chosen, 2);
        compare(findChild(editor, "title2").title, "2b");
        const walk = [[Qt.Key_Up, 1], [Qt.Key_Up, 1], [Qt.Key_Down, 2], [Qt.Key_Down, 2], [Qt.Key_Right, 3],
            [Qt.Key_Left, 1], [Qt.Key_Down, 2], [Qt.Key_Left, 0]];
        for (const [key, window] of walk) {
            keyClick(key);
            compare(editor.chosen, window);
        }
    }

    function test_a_stack_in_the_picture() {
        const named = names => names.map(name => ({ name: name }));
        editor.stacks = [null, null, { programs: named(["Files", "Mail", "Text"]), front: 1 }];
        const band = findChild(editor, "stack2");
        verify(band.visible && !findChild(editor, "title2").visible && !findChild(editor, "stack0").visible);
        compare(findChild(editor, "more2").text, "and 2 more");
        compare(findChild(band, "part0").text, "Files");
        verify(findChild(band, "part1").visible, "its name is plain while another window is chosen");
        mouseClick(band, band.width - 10, 5);
        compare([editor.chosen, turned], [2, [[2, 2]]], "a click on a part chooses the window too");
        verify(!findChild(band, "part1").visible);
        mouseClick(band, 10, 5);
        keyClick(Qt.Key_H, Qt.AltModifier);
        keyClick(Qt.Key_L, Qt.AltModifier);
        compare(turned, [[2, 2], [2, 0], [2, 0], [2, 2]]);
        editor.stacks = [null, null, { programs: named(["Files", "Mail"]), front: 1 }];
        keyClick(Qt.Key_L, Qt.AltModifier);
        compare(turned.length, 4, "there is none after the last");
        keyClick(Qt.Key_Left);
        keyClick(Qt.Key_L, Qt.AltModifier);
        compare([editor.chosen, turned.length], [1, 4], "nor in a window that is no stack");
        editor.stacks = [null, null, { programs: [], front: 0 }];
        verify(findChild(editor, "title2").visible && !band.visible);
        compare(findChild(editor, "title2").title, "Stack");
    }

    function test_the_number_of_a_low_stack_can_be_read_data() {
        return [[20, 100], [20, 200], [20, 400], [60, 100], [60, 200], [60, 400]]
            .map(([width, height]) => ({ tag: `${width} ${height}`, width: width, height: height }));
    }

    function test_the_number_of_a_low_stack_can_be_read(row) {
        const before = editor.height;
        editor.height = row.height;
        layout = { name: "One", widths: [row.width, 100 - row.width], below: [[{ height: 15 }], []] };
        editor.stacks = [null, { programs: [{ name: "A" }, { name: "B" }], front: 0 }, null];
        const number = findChild(editor, "number1"), band = findChild(editor, "stack1");
        verify(!band.visible || band.x >= number.x + number.width || band.y >= number.y + number.height);
        editor.height = before;
    }

    function test_many_in_a_narrow_stack() {
        layout = { name: "One", widths: [90, 5, 5] };
        const names = Array.from({ length: 18 }, (_, index) => ({ name: "P" + index }));
        editor.stacks = [null, { programs: names, front: 3 }, null];
        const band = findChild(editor, "stack1");
        verify(band.lines);
        for (let index = 1; index <= 18; index++)
            verify(band.start(index) >= band.start(index - 1), "no part lies over another");
    }

    function test_a_height_is_typed() {
        verify(!findChild(row, "height"), "a window alone in its place has none");
        splitLayout();
        verify(!findChild(row, "height"));
        editor.chosen = 2;
        const box = findChild(findChild(row, "height"), "input");
        compare(box.text, "40");
        box.forceActiveFocus();
        box.selectAll();
        type("55");
        compare(trying.below[1][0].height, 55);
        compare(row.limits, { was: 40, least: 15, most: 85 });
        verify(row.undo());
        compare(box.text, "40");
        box.selectAll();
        type("99");
        keyClick(Qt.Key_Return);
        compare(layout.below[1][0].height, 85, "the nearest that can be");
        compare(saved, [40, 25, 35]);
    }

    function test_places() {
        mouseClick(findChild(row, "less"));
        compare(saved, [62, 38]);
        mouseClick(findChild(row, "equal"));
        compare(saved, [50, 50]);
        verify(!findChild(row, "equal").enabled);
        mouseClick(findChild(row, "less"));
        compare(saved, [100]);
        verify(!findChild(row, "less").enabled);
        compare(findChild(editor, "grip0"), null);
        layout = { name: "One", widths: StripLayouts.equal(StripLayouts.places) };
        verify(!findChild(row, "more").enabled);
        verify(findChild(editor, "grip18").x < editor.width);
        verify(!findChild(editor, "title19").visible, "there is no room for its number");
        layout = { name: "One", widths: StripLayouts.equal(5) };
        verify(findChild(editor, "title4").visible);
        verify(row.childrenRect.width <= row.width);
    }

    function test_the_list() {
        list.chosen = "One";
        list.forceActiveFocus();
        keyClick(Qt.Key_Down);
        compare(list.chosen, "Two\u202e");
        keyClick(Qt.Key_Down);
        compare(list.chosen, "Two\u202e", "the last one stays");
        keyClick(Qt.Key_Home);
        compare(list.chosen, "One");
    }

    function test_the_list_is_read_aloud() {
        list.chosen = "One";
        list.changed = true;
        compare(findChild(list, "layout0").Accessible.name, "One, 100%, Not saved");
        compare(findChild(list, "layout1").Accessible.name, "Two\u202e, 50/50:60+40%");
        list.changed = false;
        compare(findChild(list, "layout0").Accessible.name, "One, 100%");
    }
}
