// SPDX-License-Identifier: GPL-3.0-or-later
// The square that is cut out of a picture: its "x", "y" and "side" as parts of the picture's width, and the "aspect" of
// the picture, its height by its width.
.pragma library

// The smallest side that can be chosen.
const least = 0.04;

/** Returns the largest square in the middle of a picture. */
function whole(aspect) {
    const side = Math.min(1, aspect);
    return { x: (1 - side) / 2, y: (aspect - side) / 2, side: side, aspect: aspect };
}

/** Returns the square moved to another place, as far as the picture goes. */
function placed(square, x, y) {
    const within = (value, most) => Math.max(0, Math.min(value, most));
    return { x: within(x, 1 - square.side), y: within(y, square.aspect - square.side), side: square.side, aspect: square.aspect };
}

/** Returns the square with a side so many times as long, around the same middle where there is room. */
function sized(square, by) {
    const most = Math.min(1, square.aspect), side = Math.max(Math.min(least, most), Math.min(square.side * by, most));
    const back = (square.side - side) / 2;
    return placed({ side: side, aspect: square.aspect }, square.x + back, square.y + back);
}
