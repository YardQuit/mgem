// SPDX-License-Identifier: GPL-3.0-or-later
//
// Going a page down or up by keys: which keys do it, and what they move. An item with a
// selection of its own takes part with a function "page(by)", which goes a page down with 1
// and up with -1, and returns whether there was anything to move.
.pragma library
.import "Places.js" as Places

/** Returns 1 for Page Down alone, -1 for Page Up alone, and 0 for any other key. */
function way(key, modifiers) {
    if (modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
        return 0;
    return key === Qt.Key_PageDown ? 1 : key === Qt.Key_PageUp ? -1 : 0;
}

/** Returns how many rows a page is: those seen whole less one, and at least one. */
function rows(seen, row) {
    return Math.max(1, Math.floor(seen / row) - 1);
}

/** Returns the place that is so many further in a list of `count`, or -1 where there is none. */
function further(from, steps, count) {
    return count > 0 ? Math.max(0, Math.min(count - 1, Math.max(0, from) + steps)) : -1;
}

/**
 * Goes a page down, with `by` 1, or up, in what is nearest around the item with the keyboard,
 * as far out as `end`, or else in `paged`. A page of what is scrolled is what is seen less a
 * `line`.
 */
function turn(focused, end, paged, by, line) {
    if (Places.within(focused, end)) {
        for (let item = focused; item && item !== end; item = item.parent)
            if (turned(item, focused, by, line))
                return;
    }
    if (paged)
        turned(paged, focused, by, line);
}

function turned(item, focused, by, line) {
    if (typeof item.page === "function" && item.page(by))
        return true;
    if (item.contentY === undefined || item.contentHeight <= item.height + 0.5)
        return false;
    const top = item.originY - item.topMargin;
    const end = Math.max(top, item.originY + item.contentHeight + item.bottomMargin - item.height);
    const to = Math.round(Math.max(top, Math.min(end, item.contentY + by * Math.max(line, item.height - line))));
    if (Math.abs(to - item.contentY) < 1)
        return false;
    item.cancelFlick();
    item.contentY = to;
    keepSeen(item, focused);
    return true;
}

// What has the keyboard is not left out of sight: the first thing in view that Tab goes to
// gets it, or else what was scrolled.
function keepSeen(pane, focused) {
    if (!focused || focused === pane || !Places.within(focused, pane.contentItem))
        return;
    const place = item => Places.topIn(item, pane.contentItem) - pane.contentY;
    if (place(focused) < pane.height && place(focused) + focused.height > 0)
        return;
    // With the room that is kept around what Tab goes to, so that nothing moves again.
    const room = 12;
    let best = null;
    for (let item = focused.nextItemInFocusChain(true), count = 0; item && item !== focused && count < 1000;
            item = item.nextItemInFocusChain(true), count++) {
        if (item !== pane && Places.within(item, pane.contentItem) && place(item) >= room
                && place(item) + item.height <= pane.height - room && (!best || place(item) < place(best)))
            best = item;
    }
    (best ?? pane).forceActiveFocus();
}
