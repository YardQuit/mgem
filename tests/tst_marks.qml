// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit
import Mgem.Screenshot
import "../qml/Mgem/Screenshot/Marks.js" as Marks

Item {
    id: page
    width: 300
    height: 200

    MarkedPicture {
        id: marked
        size: [200, 100]
        marks: []
    }
    PenArea { id: pen; y: 100; width: 200; height: 100 }
    SignalSpy { id: drawn; target: pen; signalName: "drawn" }

    TestCase {
        name: "Marks"
        readonly property var one: ({ kind: "cover", part: [1, 2, 3, 4] })
        readonly property var other: ({ kind: "cut", part: [10, 20, 30, 40] })

        function test_history() {
            let history = Marks.add(Marks.add(Marks.nothing, one), other);
            compare(history.done, [one, other]);
            history = Marks.undo(history);
            compare(history, { done: [one], undone: [other] });
            history = Marks.undo(Marks.undo(history));
            compare(history, { done: [], undone: [one, other] }, "there is nothing before the first");
            history = Marks.redo(history);
            compare(history.done, [one]);
            compare(Marks.add(history, one).undone, [], "another way is begun");
            compare(Marks.redo(Marks.nothing), Marks.nothing);
            compare(Marks.nothing.done.length, 0);
        }

        function test_same() {
            const cover = { kind: "cover", part: [1, 2, 3, 4] };
            verify(Marks.same([], []));
            verify(Marks.same([one, other], [one, other]));
            verify(!Marks.same([one], []));
            verify(!Marks.same([one], [cover]), "undone and done anew is another one");
        }

        function test_left() {
            compare(Marks.left([], [200, 100]), [0, 0, 200, 100]);
            compare(Marks.left([other, one, { kind: "cut", part: [12, 22, 5, 5] }, one], [200, 100]), [12, 22, 5, 5]);
        }

        function test_arrow() {
            const [shaft, head] = Marks.arrow([10, 10], [110, 10], 4);
            compare(shaft, [[10, 10], [110, 10]]);
            compare(head[1], [110, 10]);
            verify(head[0][0] < 110 && head[2][0] < 110 && head[0][1] < 10 !== head[2][1] < 10);
            // A short one has a head that is no longer than itself.
            verify(Math.hypot(...Marks.arrow([0, 0], [3, 0], 8)[1][0].map((value, side) => value - [3, 0][side])) <= 3.001);
        }

        function test_places() {
            compare(Marks.places([one, { kind: "line", lines: [[[0, 0], [1, 1]], [[0, 0], [1, 1], [2, 2]]] }]), 5);
        }
    }

    TestCase {
        name: "MarkedPicture"
        when: windowShown

        function at(x, y) {
            return grabImage(marked).pixel(x, y).toString();
        }

        function test_marks_are_seen() {
            marked.marks = [];
            compare(at(50, 50), "#ffffff", "what can be seen through is white");
            marked.marks = [{ kind: "line", lines: [[[10, 50], [90, 50]]], colour: "#d02020", width: 6 }];
            compare(at(50, 50), "#d02020");
            marked.marks = marked.marks.concat([{ kind: "cover", part: [40, 40, 20, 20] }]);
            compare(at(50, 50), "#000000");
            compare(at(40, 40), "#000000");
            compare(at(59, 59), "#000000");
            compare(at(39, 45), "#ffffff");
            compare(at(60, 45), "#ffffff");
            compare(at(80, 50), "#d02020");
            marked.marks = marked.marks.concat([{ kind: "line", lines: [[[10, 50], [90, 50]]], colour: "#ffffff", width: 2 }]);
            compare(at(50, 50), "#ffffff", "what comes later is over it");
        }

        function test_a_text_is_no_markup() {
            marked.marks = [{ kind: "text", place: [10, 10], text: "<img src='file:///etc/passwd'>", colour: "#000000", size: 20 }];
            const text = marked.children.length && grabImage(marked);
            let dark = 0;
            for (let x = 0; x < 200; x++)
                dark += text.red(x, 22) < 128;
            verify(dark > 5);
        }
    }

    TestCase {
        name: "PenArea"
        when: windowShown

        function init() {
            pen.most = 20000;
            drawn.clear();
        }

        function test_a_line() {
            mousePress(pen, 10, 10);
            mouseMove(pen, 20, 10);
            compare(pen.line, [[10, 10], [20, 10]]);
            mouseMove(pen, 20, 10);
            mouseMove(pen, 500, -50);
            mouseRelease(pen, 500, -50);
            compare(drawn.signalArguments[0][0], [[10, 10], [20, 10], [200, 0]]);
            compare(pen.line, []);
        }

        function test_a_point_is_a_short_line() {
            mouseClick(pen, 50, 50);
            compare(drawn.signalArguments[0][0], [[50, 50], [48.5, 50]]);
        }

        function test_no_more_than_there_may_be() {
            pen.most = 2;
            mousePress(pen, 10, 10);
            mouseMove(pen, 20, 10);
            mouseMove(pen, 30, 10);
            mouseRelease(pen, 30, 10);
            compare(drawn.signalArguments[0][0], [[10, 10], [20, 10]]);
            pen.most = 1;
            mouseClick(pen, 50, 50);
            compare(drawn.count, 1);
        }
    }
}
