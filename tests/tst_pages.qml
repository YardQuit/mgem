// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Pdf/Pages.js" as Pages

TestCase {
    name: "Pages"

    readonly property var sizes: [[100, 200], [300, 100], [100, 200]]

    function test_layout() {
        const places = Pages.layout(sizes, 2, 500);
        compare(places.width, 624, "the widest with the room around it");
        compare(places.height, 12 + 400 + 12 + 200 + 12 + 400 + 12);
        compare(places.boxes[0].x, 212, "a narrow one is in the middle");
        compare(places.boxes[1].y, 424);
        compare(Pages.layout(sizes, 1, 1000).width, 1000);
        compare(Pages.fitting(sizes, 324), 1);
        compare(Pages.fittingWhole(sizes, 324, 124), 0.5, "the tallest is seen whole");
        compare(Pages.fittingWhole(sizes, 174, 5000), 0.5, "and the widest");
        compare(Pages.fittingWhole([], 100, 100), 1);
        compare(Pages.layout([], 1, 100).boxes, []);
    }

    function test_places() {
        const boxes = Pages.layout(sizes, 2, 500).boxes;
        compare([0, 412, 413, 424, 624, 5000].map(y => Pages.pageAt(boxes, y)), [0, 0, 1, 1, 1, 2]);
        compare(Pages.placeAt(boxes, 2, 222, 32), { page: 0, x: 5, y: 10 });
        compare(Pages.placeAt(boxes, 2, 0, 9999), { page: 2, x: 0, y: 200 });
        compare(Pages.placeOn(boxes, 2, 0, 0, 9999), { page: 0, x: 0, y: 200 });
    }

    function test_within() {
        const area = [10, 20, 30, 5];
        verify(Pages.within(area, 10, 25) && Pages.within(area, 40, 20));
        verify(!Pages.within(area, 9, 22) && !Pages.within(area, 20, 26));
    }

    function test_parts() {
        const a = { page: 0, x: 5, y: 10 }, b = { page: 2, x: 7, y: 8 };
        const all = [{ page: 0, start: [5, 10], end: [100, 200] }, { page: 1, start: [0, 0], end: [300, 100] },
                     { page: 2, start: [0, 0], end: [7, 8] }];
        compare(Pages.parts(sizes, a, b), all);
        compare(Pages.parts(sizes, b, a), all, "upwards it is the same");
        const c = { page: 0, x: 1, y: 2 };
        compare(Pages.parts(sizes, a, c), [{ page: 0, start: [5, 10], end: [1, 2] }]);
    }

    function test_pixels() {
        compare(Pages.pixels([100, 200], 2, 1e6), [200, 400]);
        const [width, height] = Pages.pixels([1000, 2000], 8, 24000000);
        verify(width * height <= 24000000 && width * height > 23900000);
        compare(Pages.pixels([0.01, 14400], 1, 1e6)[0], 1);
    }

    function test_smallest() {
        const large = { area: [0, 0, 100, 100] }, small = { area: [40, 40, 10, 10] };
        for (const entries of [[large, small], [small, large]]) {
            compare(Pages.smallestAt(entries, 45, 45), small);
            compare(Pages.smallestAt(entries, 5, 5), large);
            compare(Pages.smallestAt(entries, 200, 5), null);
        }
    }

    function test_host() {
        const hosts = { "https://example.org/a": "example.org", "https://bank.com@example.org/": "example.org",
            "HTTP://example.org:81?x@y": "example.org:81",
            "https://a@b@example.org#@c": "example.org",
            "mailto:me@example.org?subject=a": "me@example.org" };
        for (const uri in hosts)
            compare(Pages.hostOf(uri), hosts[uri], uri);
    }
}
