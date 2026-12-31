// SPDX-License-Identifier: GPL-3.0-or-later
// Parts of a picture of a screen. A part is [left, top, width, height] in whole pixels, all of it on the screen, whose
// size is [width, height] in pixels too. A place is { x, y } in units of length, with `ratio` pixels to one.
.pragma library

const limited = (value, least, most) => Math.max(least, Math.min(most, value));

// Returns the part between two edges on each side, as far as it is on the screen, or null when nothing of it is.
function within(left, top, right, bottom, size) {
    const [x, y] = [limited(left, 0, size[0]), limited(top, 0, size[1])];
    const [width, height] = [limited(right, 0, size[0]) - x, limited(bottom, 0, size[1]) - y];
    return width > 0 && height > 0 ? [x, y, width, height] : null;
}

/** Returns the part between two places. It has at least one pixel. */
function between(from, to, ratio, size) {
    const [left, right, top, bottom] = [Math.min(from.x, to.x), Math.max(from.x, to.x), Math.min(from.y, to.y),
        Math.max(from.y, to.y)].map(value => Math.round(value * ratio));
    const x = limited(left, 0, size[0] - 1), y = limited(top, 0, size[1] - 1);
    return within(x, y, Math.max(x + 1, right), Math.max(y + 1, bottom), size);
}

// Returns the edges of a window in pixels, [left, top, right, bottom], and how far those of its part are outside of
// them.
function edges(window, framed, ratio) {
    const [x, y, width, height] = window.place, [left, above, right, below] = framed ? window.around : [0, 0, 0, 0];
    const pixels = value => Math.round(value * ratio);
    const own = [pixels(x), pixels(y), pixels(x + width), pixels(y + height)];
    // As they are drawn: the window and its frame as one box in whole pixels, and Hyprland's line in whole pixels around
    // that. The frame has nothing at the sides, so what is there is the line, which is as wide on all four.
    const line = pixels(left);
    const outer = [own[0] - line, pixels(y - above + left) - line, own[2] + pixels(right),
        pixels(y + height + below - right) + pixels(right)];
    return { own: own, around: outer.map((edge, side) => Math.abs(edge - own[side])) };
}

/**
 * Returns the part that a window has, as pictures.seen has it, with the frame around it or without, or null when
 * nothing of it is on the screen.
 */
function ofWindow(window, framed, ratio, size) {
    const { own, around } = edges(window, framed, ratio);
    return within(own[0] - around[0], own[1] - around[1], own[2] + around[2], own[3] + around[3], size);
}

/**
 * Returns by what one finds the part of a window again when the window has moved, in pixels: [left, above, right, below],
 * how much of what is around the window belongs to it, and [x, y], where in all that the part begins. That is not 0 when
 * the edge of the screen cuts it.
 */
function around(window, framed, ratio, size) {
    const { own, around } = edges(window, framed, ratio), part = ofWindow(window, framed, ratio, size);
    return around.concat(part[0] - own[0] + around[0], part[1] - own[1] + around[1]);
}

/** Returns the window in front at a place on a screen, or null. Those that can be seen are listed from the front. */
function windowAt(windows, screen, place) {
    return windows.find(window => {
        const [x, y, width, height] = window.place, [left, above, right, below] = window.around;
        return window.screen === screen && place.x >= x - left && place.x < x + width + right
            && place.y >= y - above && place.y < y + height + below;
    }) ?? null;
}

/** Returns the part that the keyboard begins with: the middle of the screen. */
function middle(size) {
    return [size[0] >> 2, size[1] >> 2, size[0] >> 1, size[1] >> 1];
}

/** Returns a part moved by so many pixels, as far as it stays on the screen. */
function moved(part, across, down, size) {
    return [limited(part[0] + across, 0, size[0] - part[2]), limited(part[1] + down, 0, size[1] - part[3]),
        part[2], part[3]];
}

/**
 * Returns what a key makes of a part, or of null for none yet: the arrows move it by ten pixels, with Shift they move
 * its lower right corner, and with Ctrl it is one pixel. It is undefined for any other key.
 */
function pressed(part, key, held, size) {
    const way = { [Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1] }[key];
    if (!way)
        return undefined;
    const step = held & Qt.ControlModifier ? 1 : 10;
    return part ? (held & Qt.ShiftModifier ? sized : moved)(part, way[0] * step, way[1] * step, size) : middle(size);
}

/** Returns a part with its lower right corner moved so, as far as that is on the screen. */
function sized(part, across, down, size) {
    return [part[0], part[1], limited(part[2] + across, 1, size[0] - part[0]),
        limited(part[3] + down, 1, size[1] - part[1])];
}
