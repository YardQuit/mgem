.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// A signature drawn by hand, and where it stands on a page. A drawing is { shape, strokes }: how many times as wide as
// high it is, and its lines, each a list of places [x, y] that are parts of it, from 0 to 1. An area is
// [x, y, width, height] in points.

/** How many places there can be in the lines of a drawing, as in answers.py. */
const MOST = 20000;
/** The least width and height of what is placed. */
const LEAST = 12;

/** Returns lines, drawn anywhere, as a drawing that fills its own room, or null when there are none. */
function fitted(lines) {
    lines = lines.filter(line => line.length > 1);
    const all = [].concat(...lines);
    if (!all.length)
        return null;
    const [left, right, top, foot] = [[0, Math.min], [0, Math.max], [1, Math.min], [1, Math.max]]
        .map(([side, which]) => all.reduce((most, place) => which(most, place[side]), all[0][side]));
    // One straight line has a room too.
    const wide = Math.max(right - left, (foot - top) / 20, 1), high = Math.max(foot - top, wide / 20);
    return { shape: wide / high,
             strokes: lines.map(line => line.map(([x, y]) => [(x - left) / wide, (y - top) / high])) };
}

/** Returns the lines of a drawing as they are in an area. */
function linesIn(drawing, area) {
    return drawing.strokes.map(line => line.map(([x, y]) => [area[0] + x * area[2], area[1] + y * area[3]]));
}

/** Returns the drawing that a kept text stands for, or null when it is none. */
function read(text) {
    let found;
    try {
        found = JSON.parse(text);
    } catch (error) {
        return null;
    }
    const part = side => typeof side === "number" && side >= 0 && side <= 1;
    const place = one => Array.isArray(one) && one.length === 2 && one.every(part);
    const good = found && found.shape >= 0.01 && found.shape <= 100
        && Array.isArray(found.strokes) && found.strokes.length > 0
        && found.strokes.every(line => Array.isArray(line) && line.length > 1 && line.every(place))
        && found.strokes.reduce((sum, line) => sum + line.length, 0) <= MOST;
    return good ? { shape: found.shape, strokes: found.strokes } : null;
}

/** Returns how wide the pen is for a drawing in an area. */
function pen(area) {
    return Math.max(0.3, (area[2] + area[3]) * 0.006);
}

/** Returns the largest area of a shape within another one, at its left side and halfway up. */
function within(shape, area) {
    const wide = Math.min(area[2], area[3] * shape);
    return [area[0], area[1] + (area[3] - wide / shape) / 2, wide, wide / shape];
}

/** Returns where a drawing of a shape, or none for 0, and the words of a signature stand in its area. */
function parts(area, shape) {
    const edge = Math.min(area[2], area[3]) * 0.06;
    const [left, top, wide, high] = [area[0] + edge, area[1] + edge, area[2] - 2 * edge, area[3] - 2 * edge];
    if (!shape)
        return { ink: null, words: [left, top, wide, high] };
    const upper = high * 0.62;
    return { ink: within(shape, [left, top, wide, upper - edge]), words: [left, top + upper, wide, high - upper] };
}

/** Returns the area that a shape stands in at first, on a page of a size, around a place { x, y } on it. */
function begin(shape, size, place) {
    const [wide, high] = within(shape, [0, 0, Math.min(180, size[0] / 2), Math.min(120, size[1] / 3)]).slice(2);
    return moved([place.x - wide / 2, place.y - high / 2, wide, high], 0, 0, size);
}

/** Returns an area moved by so much, as far as it stays on a page of a size. */
function moved(area, x, y, size) {
    const [left, top, wide, high] = area;
    const kept = (place, most) => Math.max(0, Math.min(most, place));
    return [kept(left + x, size[0] - wide), kept(top + y, size[1] - high), wide, high];
}

/** Returns an area with its lower right corner at a place, as far as that is on a page of a size. It keeps its shape,
    unless that is 0. */
function sized(area, shape, x, y, size) {
    const [left, top] = area, room = [size[0] - left, size[1] - top];
    if (!shape)
        return [left, top, Math.max(Math.min(LEAST, room[0]), Math.min(room[0], x - left)),
                Math.max(Math.min(LEAST, room[1]), Math.min(room[1], y - top))];
    // The larger of the two that the corner asks for.
    const least = LEAST * Math.max(1, shape), wide = Math.max(least, x - left, (y - top) * shape);
    const kept = Math.min(wide, room[0], room[1] * shape);
    return [left, top, kept, kept / shape];
}
