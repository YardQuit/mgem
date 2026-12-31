// SPDX-License-Identifier: GPL-3.0-or-later
// What is put on a picture, in the order in which it was done. All places are in pixels of the picture, [x, y], and a part
// is [left, top, width, height] in whole ones. A mark is one of
//     { kind: "line", lines, colour, width }     drawn by hand, or an arrow
//     { kind: "text", place, text, colour, size }
//     { kind: "cover", part }                    solid
//     { kind: "cut", part }                      what is left of the picture
// `history` has those that are `done` and those that were `undone` since, the last one first.
.pragma library

/** How many places the lines of a picture can have, so that it does not become slow. */
const mostPlaces = 100000;

const nothing = { done: [], undone: [] };

/** Returns the history with one more mark. What was undone cannot come back then. */
function add(history, mark) {
    return { done: history.done.concat([mark]), undone: [] };
}

function undo({ done, undone }) {
    return done.length ? { done: done.slice(0, -1), undone: [done[done.length - 1]].concat(undone) } : { done, undone };
}

function redo({ done, undone }) {
    return undone.length ? { done: done.concat([undone[0]]), undone: undone.slice(1) } : { done, undone };
}

/** Whether two lists of marks from one history are the same. */
function same(one, other) {
    return one.length === other.length && one[one.length - 1] === other[other.length - 1];
}

/** Returns the part of a picture of a size, [width, height], that is left of it. */
function left(marks, size) {
    return marks.filter(mark => mark.kind === "cut").pop()?.part ?? [0, 0, size[0], size[1]];
}

/** Returns the lines of an arrow: the shaft, and the head at its end, larger for a wider pen. */
function arrow(from, to, width) {
    const along = Math.atan2(to[1] - from[1], to[0] - from[0]), long = Math.hypot(to[0] - from[0], to[1] - from[1]);
    const head = Math.min(long, width * 3 + 8);
    const side = turn => [to[0] - head * Math.cos(along + turn), to[1] - head * Math.sin(along + turn)];
    return [[from, to], [side(0.5), to, side(-0.5)]];
}

/** Returns how many places there are in the lines of all marks. */
function places(marks) {
    return marks.filter(mark => mark.kind === "line").reduce((sum, mark) =>
        mark.lines.reduce((all, line) => all + line.length, sum), 0);
}
