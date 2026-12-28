.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// The order of a document's pages while it is changed: a list of { page, turn }, with the number of the page
// in the file and the degrees that it is turned to the right, 0 to 270. What is chosen is a sorted list of
// places in that order. Nothing here changes what it is given.

/** Returns the order of a file with `count` pages as they are. */
function start(count) {
    return Array.from({ length: count }, (_, page) => ({ page: page, turn: 0 }));
}

/** Returns whether an order differs from that of a file with `count` pages. */
function changed(order, count) {
    return order.length !== count || order.some((entry, at) => entry.page !== at || entry.turn !== 0);
}

/** Returns the order with the chosen pages turned to the right by so many degrees, a multiple of 90. */
function turned(order, chosen, by) {
    const next = order.slice();
    for (const at of chosen)
        next[at] = { page: next[at].page, turn: ((next[at].turn + by) % 360 + 360) % 360 };
    return next;
}

/** Returns the order without the chosen pages. */
function without(order, chosen) {
    const gone = new Set(chosen);
    return order.filter((_, at) => !gone.has(at));
}

/** Returns `{ order, chosen }` with the chosen pages together before the one that is at `to` now, or at the end. */
function moved(order, chosen, to) {
    const gone = new Set(chosen), start = to - chosen.filter(at => at < to).length;
    const next = order.filter((_, at) => !gone.has(at));
    next.splice(start, 0, ...chosen.map(at => order[at]));
    return { order: next, chosen: chosen.map((_, by) => start + by) };
}

/** Returns the places from one to another, whichever is first. */
function range(from, to) {
    const first = Math.min(from, to);
    return Array.from({ length: Math.abs(to - from) + 1 }, (_, by) => first + by);
}

/** Returns what is chosen when one more place is, or no longer when it was. */
function toggled(chosen, at) {
    return chosen.includes(at) ? chosen.filter(other => other !== at) : chosen.concat(at).sort((a, b) => a - b);
}
