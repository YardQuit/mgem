// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest

TestCase {
    id: test
    name: "FieldEditor"
    when: windowShown
    width: 400
    height: 400

    // It is not for use outside of its module, and so has no name here.
    readonly property var maker: Qt.createComponent("../qml/Mgem/Pdf/FieldEditor.qml")

    // Returns an editor that has begun with a field.
    function begun(field: var): var {
        const editor = createTemporaryObject(maker, test, { width: 200, height: 40, enlarged: 1 });
        editor.field = Object.assign({ field: 1, area: [0, 0, 200, 40], name: "", most: 0 }, field);
        tryVerify(() => editor.begun);
        return editor;
    }

    function test_untouched_data() {
        return [
            { tag: "longer than the form allows", kind: "text", value: "abcdef", most: 3 },
            { tag: "lines longer than that", kind: "lines", value: "abc\ndef", most: 3 },
            { tag: "very long", kind: "text", value: "a".repeat(40000) },
            { tag: "a space that does not break", kind: "lines", value: "a\u00a0b" },
            { tag: "another end of a line", kind: "lines", value: "a\u2028b\rc" },
            { tag: "a line break in one line", kind: "text", value: "a\nb" },
            { tag: "choices", kind: "choice", value: [1], choices: ["a", "b"] }
        ];
    }
    function test_untouched(data) {
        const editor = begun(data);
        verify(!editor.changed, "what nobody has touched is not changed");
        if (data.most)
            compare(editor.value, data.value, "and not cut");
    }

    function test_typed() {
        for (const kind of ["text", "lines"]) {
            const editor = begun({ kind: kind, value: "ab", most: 3 });
            keyClick(Qt.Key_End);
            keyClick(Qt.Key_C);
            verify(editor.changed);
            keyClick(Qt.Key_D);
            compare(editor.value, "abc", "no more than the form allows");
        }
    }

    function test_fixed() {
        const editor = begun({ kind: "lines", value: "ab", fixed: true });
        keyClick(Qt.Key_C);
        verify(!editor.changed, "a note that is locked can only be read");
    }

    function test_choices_are_shown_on_one_line() {
        const editor = begun({ kind: "choice", value: [0], choices: ["a\nb\u202e"] });
        compare(findChild(editor, "list").items[0].name, "a\ufffdb\ufffd");
    }
}
