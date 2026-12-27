// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

/**
 * Returns how far an item is below the top of another one that it is in. In a binding it follows
 * when something in between moves, which mapToItem does not.
 */
function topIn(item, outer) {
    let top = 0;
    for (; item && item !== outer; item = item.parent)
        top += item.y;
    return top;
}
