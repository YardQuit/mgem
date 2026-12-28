// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Pdf/Redaction.js" as Redaction

TestCase {
    name: "Redaction"

    readonly property var one: ({ page: 0, areas: [[10, 10, 50, 12], [10, 24, 20, 12]] })
    readonly property var two: ({ page: 1, areas: [[10, 10, 50, 12]] })

    function test_places() {
        const first = { mark: "redact", places: [one, two] };
        const back = { mark: "spare", places: [JSON.parse(JSON.stringify(one))] };
        compare(Redaction.places([]), []);
        compare(Redaction.places([[65536, "a"], { mark: "note" }, first]), [one, two]);
        compare(Redaction.places([first, back]), [two], "one is taken back, and not that on another page");
        compare(Redaction.places([first, back, first]).length, 2, "and marked again");
        compare(Redaction.fresh([one], [one, two]), [two]);
    }

    function test_seen() {
        verify(Redaction.isSeen([65536, "a"]));
        verify(Redaction.isSeen({ mark: "highlight" }));
        verify(!Redaction.isSeen({ mark: "redact" }));
        verify(!Redaction.isSeen({ mark: "spare" }));
    }

    function test_placeAt() {
        compare(Redaction.placeAt([one, two], 0, 15, 30), one, "in its second line");
        compare(Redaction.placeAt([one, two], 1, 15, 30), null);
        compare(Redaction.areaOf({ x: 9, y: 2 }, { x: 4, y: 8 }), [4, 2, 5, 6]);
    }
}
