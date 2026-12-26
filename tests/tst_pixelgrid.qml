// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit

TestCase {
    name: "PixelGrid"

    PixelGrid { id: grid }

    function test_whole_pixels_data() {
        return [
            { tag: "1", ratio: 1, thickness: 1 },
            { tag: "1.25", ratio: 1.25, thickness: 1 },
            { tag: "1.5", ratio: 1.5, thickness: 1 },
            { tag: "2", ratio: 2, thickness: 2 },
            { tag: "3", ratio: 3, thickness: 3 }
        ];
    }

    function test_whole_pixels(row) {
        grid.ratio = row.ratio;
        fuzzyCompare(grid.line * row.ratio, row.thickness, 1e-9);
        for (let value = 0; value < 30; value += 0.7) {
            const pixels = grid.snap(value) * row.ratio;
            fuzzyCompare(pixels, Math.round(pixels), 1e-9);
            verify(Math.abs(grid.snap(value) - value) <= 0.5 / row.ratio + 1e-9);
        }
    }
}
