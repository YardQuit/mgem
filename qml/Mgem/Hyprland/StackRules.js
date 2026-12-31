// SPDX-License-Identifier: GPL-3.0-or-later
// The stacks that are remembered, as hyprland/stacks.lua tells of them.
.pragma library

/**
 * Returns the places in an event such as "mgem-kept-stacks 2 4:100,50,300,200", by the name of the workspace: a
 * rectangle, or null for a stack that is laid out.
 */
function places(event) {
    const found = {};
    for (const word of event.split(" ").slice(1)) {
        const parts = /^(\d+)(?::(-?\d+),(-?\d+),(\d+),(\d+))?$/.exec(word);
        if (parts)
            found[parts[1]] = parts[2] === undefined ? null : Qt.rect(...parts.slice(2).map(Number));
    }
    return found;
}
