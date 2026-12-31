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

    property var saved: [40, 25, 35]
    property var trying: null
    property var asked: []
    property int programAsked: 0

    // As the window does it.
    function take(widths) {
        asked = asked.concat([widths]);
        saved = widths;
        trying = null;
    }

    WidthsEditor {
        id: editor
        width: 600
        height: 200
        widths: test.trying ?? test.saved
        onTried: widths => test.trying = widths
        onWanted: widths => test.take(widths)
        programs: [{ name: "Mail", icon: "folder" }, null, { name: "gone", icon: "", missing: true }]
        onPicked: place => chosen = place
        onAsked: test.programAsked += 1
    }
    WidthsRow {
        id: row
        y: 220
        width: 600
        saved: test.saved
        widths: test.trying ?? saved
        onTried: widths => test.trying = widths
        onWanted: widths => test.take(widths)
    }
    LayoutList {
        id: list
        y: 400
        width: 200
        height: 80
        layouts: [{ name: "One", widths: [100] }, { name: "Two\u202e", widths: [50, 50] }]
        onPicked: name => chosen = name
    }

    LayoutDraft { id: draft }

    function init() {
        draft.drop();
        draft.stored = { name: "One", widths: [50, 50] };
        saved = [40, 25, 35];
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
        compare(trying, [45, 20, 35]);
        compare(box(0).text, "45", "the numbers follow");
        // The grip has moved along, so this is a new place on the screen.
        mouseMove(grip, 36, 20);
        compare(trying, [50, 15, 35]);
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
        compare(trying, [60, 5, 35]);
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
        saved = StripLayouts.equal(StripLayouts.places);
        verify(!findChild(row, "more").enabled);
        verify(findChild(editor, "grip18").x < editor.width);
        verify(!findChild(editor, "title19").visible, "there is no room for its number");
        saved = StripLayouts.equal(5);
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
}
