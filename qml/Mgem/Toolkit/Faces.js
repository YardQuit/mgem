// SPDX-License-Identifier: GPL-3.0-or-later
// The pictures of accounts: a picture of one's own, one of MGEM's drawings, or the first letters of the name. The last
// two are tiles in the theme's colours. Icon.qml shows them all, by names that begin with "face".
.pragma library

// The lines of each drawing, on a square of 24.
const drawings = new Map(Object.entries({
    cat: "M5 10L4.5 4.5 9 7q3-1 6 0l4.5-2.5L19 10q1 2 1 4 0 5.5-8 6-8-.5-8-6 0-2 1-4zM9 13v.5M15 13v.5M10.8"
        + " 15.7l1.2.8 1.2-.8M2.5 14.5l4 .5M2.5 17.5l4-1M21.5 14.5l-4 .5M21.5 17.5l-4-1",
    dog: "M7.5 6q4.5-2.5 9 0l1 5q.5 9-5.5 9.5-6-.5-5.5-9.5zM7.5 6L3.5 7.5Q2.5 12 4 14.5l3-2M16.5 6l4 1.5q1 4.5-.5"
        + " 7l-3-2M9.7 11v.5M14.3 11v.5M10.5 14.5h3L12 16zM12 16v1.5",
    fox: "M3.5 4L9 7.5h6L20.5 4l-.5 9-8 8-8-8zM4 13l5 1.5L12 21l3-6.5 5-1.5M8.5 11v.5M15.5 11v.5",
    owl: "M5 5l3 1.5q4-1.5 8 0L19 5v10q-1 6-7 6t-7-6zM6.5 10.5a2.7 2.7 0 1 0 5.4 0 2.7 2.7 0 1 0-5.4 0M12.1"
        + " 10.5a2.7 2.7 0 1 0 5.4 0 2.7 2.7 0 1 0-5.4 0M10.8 13.5L12 15.5l1.2-2z",
    fish: "M3 12q4.5-6 10-5.5Q17 7 18 10l3.5-3v10L18 14q-1 3-5 3.5-5.5.5-10-5.5zM7.5 11v.5M11.5 9q2 3 0 6",
    bird: "M3 15q4 0 5-5 1-5 5.5-5 3.5 0 4 3.5l3 1.5-3 1q0 8-7.5 8.5-4 0-7-4.5zM14.5 8v.5M10 13q2 3 5 0M10 19.5v2"
        + "M14 19v2.5",
    leaf: "M4.5 19.5Q3 7 20 4q1 16-12.5 15.5zM4.5 19.5L15 9M9 15h4.5M12 12V8.5",
    tree: "M12 2.5l5 6.5h-2.5l4 5.5H16l4 4.5H4l4-4.5H5.5l4-5.5H7zM10.5 19v2.5h3V19",
    mountain: "M2.5 19.5l7-12 4 6.5 2.5-3.5 5.5 9zM7 11.8l2.5 1.7 2.5-1.7M15 6.5a2 2 0 1 0 4 0 2 2 0 1 0-4 0",
    sun: "M7.5 12a4.5 4.5 0 1 0 9 0 4.5 4.5 0 1 0-9 0M12 2.5v3M12 18.5v3M2.5 12h3M18.5 12h3M5.3 5.3l2.1 2.1M16.6"
        + " 16.6l2.1 2.1M5.3 18.7l2.1-2.1M16.6 7.4l2.1-2.1",
    boat: "M2.5 15h19l-3 5h-13zM12 3v10H5.5zM13.5 6.5l5 6.5h-5z",
    rocket: "M12 2.5q5 4 4 12H8q-1-8 4-12zM8 11l-3.5 3.5V18L8 15.5M16 11l3.5 3.5V18L16 15.5M10.5 9a1.5 1.5 0 1 0 3"
        + " 0 1.5 1.5 0 1 0-3 0M10 17.5l2 4 2-4"
}));

/** Returns the names of the drawings that can be chosen. */
function names() {
    return [...drawings.keys()];
}

/** Returns whether there is a drawing with this name. */
function has(name) {
    return drawings.has(name);
}

/** Returns what a drawing is called, or the letters for an empty name. */
function title(name) {
    return name === "" ? "Letters" : name[0].toUpperCase() + name.slice(1);
}

// A letter that a word can begin with: none of the signs that mean something in markup, and none that joins another.
const letter = /[\ud800-\udbff][\udc00-\udfff]|[0-9A-Za-z\u00c0-\u02ff\u0370-\u1fff\u2070-\ud7ff\ue000-\ufdff\ufe10-\ufefe\uff00-\uffef]/;

/** Returns the first letters of the first and the last word of a name, or "?" when it has none. */
function letters(name) {
    const first = name.split(/\s+/).map(word => word.match(letter)?.[0]).filter(found => found);
    // One of Chinese, Japanese or Korean is as wide as two others.
    const some = first.length > 1 && first[0] < "\u1100" ? [first[0], first[first.length - 1]] : first.slice(0, 1);
    return some.join("").toUpperCase() || "?";
}

/**
 * Returns the "icon" and the "picture" that Icon takes for somebody with this name. The face is what mgem-faces or the
 * login program says of the account, with a "drawing" and a "picture", or nothing.
 */
function icon(face, name) {
    if (has(face?.drawing))
        return { icon: "face-" + face.drawing, picture: "" };
    return { icon: "face:" + letters(name), picture: face?.picture ?? "" };
}

/** Returns the SVG of a tile by the name of its icon, for so many pixels with lines so wide, as Drawings.js wants it. */
function tile(name, pixels, line) {
    const inside = name.startsWith("face:")
        ? `<text x="12" y="16" text-anchor="middle" font-family="@font" font-size="11" font-weight="bold" fill="@onaccent" stroke="none">${name.slice(5)}</text>`
        : `<path d="${drawings.get(name.slice(5))}" fill="none" stroke="@onaccent" stroke-width="1.4" transform="translate(2.4 2.4) scale(.8)"/>`;
    return `<rect x="${line / 2}" y="${line / 2}" width="${pixels - line}" height="${pixels - line}" rx="${pixels * 5 / 24}" fill="@accent"/>`
        + `<g transform="scale(${pixels / 24})">${inside}</g>`;
}
