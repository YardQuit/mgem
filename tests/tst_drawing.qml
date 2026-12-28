// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Pdf/Drawing.js" as Drawing

TestCase {
    name: "Drawing"

    readonly property var drawing: ({ shape: 2, strokes: [[[0, 0], [1, 1]], [[0.5, 0], [0.5, 1]]] })

    function test_fitted() {
        compare(Drawing.fitted([]), null);
        compare(Drawing.fitted([[[10, 10]]]), null, "one place is no line");
        compare(Drawing.fitted([[[10, 10], [30, 20]], [[20, 10], [20, 20]]]), drawing);
        const flat = Drawing.fitted([[[10, 10], [50, 10]]]);
        compare(flat.shape, 20, "a straight line has a room too");
        verify(Drawing.fitted([[[10, 10], [10, 50]]]).shape > 0);
    }

    function test_linesIn() {
        compare(Drawing.linesIn(drawing, [10, 20, 40, 20])[0], [[10, 20], [50, 40]]);
        compare(Drawing.fitted(Drawing.linesIn(drawing, [10, 20, 40, 20])), drawing);
    }

    function test_read() {
        compare(Drawing.read(JSON.stringify(drawing)), drawing);
        for (const wrong of ["", "null", "5", "[]", "{}", '{"shape":2,"strokes":[]}',
                             '{"shape":0,"strokes":[[[0,0],[1,1]]]}',
                             '{"shape":2,"strokes":[[[0,0]]]}', '{"shape":2,"strokes":[[[0,0],[2,1]]]}',
                             '{"shape":2,"strokes":[[[0,0],["a",1]]]}', '{"shape":2,"strokes":[[[0,0],[1]]]}'])
            compare(Drawing.read(wrong), null, wrong);
        const long = Array.from({ length: Drawing.MOST + 1 }, () => [0, 0]);
        compare(Drawing.read(JSON.stringify({ shape: 1, strokes: [long] })), null, "too long");
    }

    function test_begin() {
        compare(Drawing.begin(2, [600, 800], { x: 300, y: 400 }), [210, 355, 180, 90]);
        compare(Drawing.begin(2, [600, 800], { x: 0, y: 800 }), [0, 710, 180, 90], "it stays on the page");
        const [, , wide, high] = Drawing.begin(0.05, [100, 100], { x: 50, y: 50 });
        verify(wide <= 50 && high <= 100 / 3 + 0.001, "and is no larger than a part of it");
    }

    function test_moved() {
        compare(Drawing.moved([10, 10, 20, 10], 5, -20, [100, 100]), [15, 0, 20, 10]);
        compare(Drawing.moved([10, 10, 20, 10], 500, 500, [100, 100]), [80, 90, 20, 10]);
    }

    function test_sized() {
        const size = [100, 100];
        compare(Drawing.sized([10, 10, 20, 10], 2, 50, 12, size), [10, 10, 40, 20], "it keeps its shape");
        compare(Drawing.sized([10, 10, 20, 10], 2, 0, 0, size), [10, 10, 24, 12], "and does not vanish");
        compare(Drawing.sized([10, 50, 20, 10], 1, 500, 500, size), [10, 50, 50, 50], "or leave the page");
        compare(Drawing.sized([10, 10, 20, 10], 0, 50, 90, size), [10, 10, 40, 80]);
    }

    function test_parts() {
        const area = [10, 20, 200, 100], alone = Drawing.parts(area, 0);
        compare(alone.ink, null);
        const { ink, words } = Drawing.parts(area, 3);
        verify(ink[1] + ink[3] <= words[1], "the words are below the drawing");
        for (const part of [ink, words, alone.words])
            verify(part[0] >= 10 && part[1] >= 20 && part[0] + part[2] <= 210 && part[1] + part[3] <= 120
                && part[2] > 0 && part[3] > 0, String(part));
        fuzzyCompare(ink[2] / ink[3], 3, 0.001);
    }
}
