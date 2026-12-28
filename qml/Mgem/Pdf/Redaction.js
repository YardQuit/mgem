.pragma library
.import "Pages.js" as Pages
// SPDX-License-Identifier: GPL-3.0-or-later
// What is to become black in a PDF when it is saved. It is among the changes to the document, as read.py has them:
// { mark: "redact", places } and { mark: "spare", places } for some of these that are to stay after all. A place is
// { page, areas }, with each area as [x, y, width, height] in points.

/** Returns whether a change is seen on the pages before the document is saved. */
function isSeen(change) {
    return change.mark !== "redact" && change.mark !== "spare";
}

/** Returns the places that become black after these changes. */
function places(changes) {
    const found = new Map();
    for (const change of changes.filter(change => !isSeen(change))) {
        for (const place of change.places) {
            const key = JSON.stringify([place.page, place.areas]);
            if (change.mark === "redact")
                found.set(key, place);
            else
                found.delete(key);
        }
    }
    return Array.from(found.values());
}

/** Returns those of some new places that are not among the known ones yet. */
function fresh(known, some) {
    const keys = new Set(known.map(place => JSON.stringify([place.page, place.areas])));
    return some.filter(place => !keys.has(JSON.stringify([place.page, place.areas])));
}

/** Returns the place on a page that the point is in, the last that was marked, or null. */
function placeAt(places, page, x, y) {
    return places.filter(place => place.page === page && place.areas.some(area => Pages.within(area, x, y)))
        .pop() ?? null;
}

/** Returns the area between two points of a page. */
function areaOf(from, to) {
    return [Math.min(from.x, to.x), Math.min(from.y, to.y), Math.abs(to.x - from.x), Math.abs(to.y - from.y)];
}
