// SPDX-License-Identifier: GPL-3.0-or-later
// For menus whose lines come and go while they are open, such as those of the network and of Bluetooth.
.pragma library

/**
 * Returns the lines of the things that an open menu has, in their places. `held` is what it had, none when it has just
 * been opened, and `list` what there is now, each with a `key`. Every line keeps its place, and has its thing as
 * `[name]`; one that is no longer there keeps what it had, and is `gone`. New ones come after them while there are
 * fewer than `most` lines: `enter` returns what the line of one has besides, or null for one that is to wait.
 */
function hold(held, list, name, enter, most) {
    const now = new Map(list.map(one => [one.key, one]));
    const found = held.map(line => Object.assign({}, line,
        { [name]: now.get(line.key) ?? line[name], gone: !now.has(line.key) }));
    for (const one of list) {
        if (found.length >= most)
            break;
        const more = found.some(line => line.key === one.key) ? null : enter(one);
        if (more)
            found.push(Object.assign({ key: one.key, [name]: one, gone: false }, more));
    }
    return found;
}

/**
 * Returns what says when the lines of an open menu have changed in a way that a click aimed at one should wait for:
 * which they are, by their `tag`, in their order, and what each `does`.
 */
function steps(lines) {
    return JSON.stringify(lines.map(line => [line.tag ?? "", line.does?.what ?? ""]));
}
