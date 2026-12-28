.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Where the pages of a document are when they stand one below the other, and what is selected on them.
// Sizes of pages are [width, height] in points, and a place is { page, x, y } with x and y in points from
// the page's upper left corner.

/** The room around a page. */
const gap = 12;

/** Returns how many units of length a point takes, for the widest page to fill `width`. */
function fitting(sizes, width) {
    const widest = sizes.reduce((most, size) => Math.max(most, size[0]), 0);
    return widest > 0 ? Math.max(0.05, (width - 2 * gap) / widest) : 1;
}

/** Returns how many units of length a point takes, for any one page to be seen whole in `width` and `height`. */
function fittingWhole(sizes, width, height) {
    const tallest = sizes.reduce((most, size) => Math.max(most, size[1]), 0);
    return tallest > 0 ? Math.max(0.05, Math.min(fitting(sizes, width), (height - 2 * gap) / tallest)) : 1;
}

/** Returns the pages as boxes { x, y, width, height } at a scale, with the `width` and `height` of it all. */
function layout(sizes, scale, room) {
    // Pages that fill the room are not to be a hair wider than it.
    const widest = sizes.reduce((most, size) => Math.max(most, size[0] * scale + 2 * gap), 0);
    const width = widest < room + 0.5 ? room : widest;
    let y = gap;
    const boxes = sizes.map(size => {
        const box = { x: (width - size[0] * scale) / 2, y: y, width: size[0] * scale, height: size[1] * scale };
        y += box.height + gap;
        return box;
    });
    return { boxes: boxes, width: width, height: y };
}

/** Returns the page at a height, or the next one when it is between two; the last one below them all. */
function pageAt(boxes, y) {
    let low = 0, high = boxes.length - 1;
    while (low < high) {
        const middle = (low + high) >> 1;
        if (boxes[middle].y + boxes[middle].height < y)
            low = middle + 1;
        else
            high = middle;
    }
    return low;
}

/** Returns the place at a point of the layout. One beside a page has its nearest edge. */
function placeAt(boxes, scale, x, y) {
    return placeOn(boxes, scale, pageAt(boxes, y), x, y);
}

/** Returns the place on one page that is nearest to a point of the layout. */
function placeOn(boxes, scale, page, x, y) {
    const box = boxes[page];
    const within = (value, most) => Math.max(0, Math.min(most, value)) / scale;
    return { page: page, x: within(x - box.x, box.width), y: within(y - box.y, box.height) };
}

/** Returns whether a point is in an area [x, y, width, height]. */
function within(area, x, y) {
    return x >= area[0] && x <= area[0] + area[2] && y >= area[1] && y <= area[1] + area[3];
}

/** Returns the smallest of some entries whose `area` a point is in, or null. */
function smallestAt(entries, x, y) {
    const size = entry => entry.area[2] * entry.area[3];
    return entries.filter(entry => within(entry.area, x, y))
        .reduce((least, entry) => least && size(least) <= size(entry) ? least : entry, null);
}

/** Returns what of each page is selected from one place to another, as { page, start, end }. */
function parts(sizes, from, to) {
    const turned = to.page < from.page, first = turned ? to : from, last = turned ? from : to;
    const found = [];
    for (let page = first.page; page <= last.page; ++page)
        found.push({ page: page, start: page === first.page ? [first.x, first.y] : [0, 0],
                     end: page === last.page ? [last.x, last.y] : sizes[page] });
    return found;
}

/** Returns the size in pixels to draw a page with, smaller when it would have more than `most` points. */
function pixels(size, scale, most) {
    const less = Math.min(1, Math.sqrt(most / (size[0] * scale * size[1] * scale)));
    return size.map(side => Math.max(1, Math.min(32000, Math.floor(side * scale * less))));
}

/** Returns the name of the computer an address of the web leads to, or the person for one of mail. */
function hostOf(uri) {
    return (/^https?:\/\/(?:[^\/?#]*@)?([^\/?#]*)/i.exec(uri) ?? /^mailto:([^?]*)/i.exec(uri))?.[1] ?? "";
}
