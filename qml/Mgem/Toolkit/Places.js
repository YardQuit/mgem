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

/** Whether an item is in another one, at any depth, or is that one. */
function within(item, outer) {
    while (item && item !== outer)
        item = item.parent;
    return Boolean(item);
}

/** Returns how far a Flickable is to be scrolled to show an item in it with some `room` above and below. */
function shownAt(item, pane, room) {
    const top = topIn(item, pane.contentItem), bottom = top + item.height + room;
    if (top - room < pane.contentY)
        return Math.max(0, top - room);
    return bottom > pane.contentY + pane.height
        ? Math.max(0, Math.min(bottom, pane.contentHeight) - pane.height) : pane.contentY;
}
