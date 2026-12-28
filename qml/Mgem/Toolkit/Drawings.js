// SPDX-License-Identifier: GPL-3.0-or-later
// MGEM's icons as line drawings on a square of 24 by 24. Icon.qml shows them.
//
// A drawing is SVG markup. Shapes are paper with an ink outline unless they say
// otherwise; the words @ink, @paper, @accent and @onaccent stand for the theme's
// colours. Names follow the freedesktop icon naming specification and the
// shared MIME database where these have one.
.pragma library

const folder = '<path d="M2.5 18V6.5q0-1.5 1.5-1.5h4.6l2.2 2.3H20q1.5 0 1.5 1.5V18q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5z" fill="@accent"/>';
const panel = '<path d="M4 4.5h16q1.5 0 1.5 1.5v12q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5V6q0-1.5 1.5-1.5z"/>';
const boxes = '<path d="M8.5 5.5q0-1.5 1.5-1.5h4.4l1-1.4h3.2l1 1.4q1.4.1 1.4 1.5V15q0 1.5-1.5 1.5H10q-1.5 0-1.5-1.5z"/>'
    + '<path d="M5.5 8q0-1.5 1.5-1.5h1l1-1.4h3.2l1 1.4h3.3Q18 6.5 18 8v9.5q0 1.5-1.5 1.5H7q-1.5 0-1.5-1.5z" fill="@accent"/>'
    + '<path d="M2.5 10.5Q2.5 9 4 9h9.5q1.5 0 1.5 1.5V20q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5z"/>';
const disc = '<circle cx="12" cy="12" r="9.5"/><path d="M12 5.5A6.5 6.5 0 0 1 18.5 12M12 18.5A6.5 6.5 0 0 1 5.5 12" fill="none"/>'
    + '<circle cx="12" cy="12" r="2.8" fill="@accent"/>';
const bin = '<path d="M5.4 8.5l.8 11.5q.1 1.5 1.6 1.5h8.4q1.5 0 1.6-1.5l.8-11.5z"/><path d="M8.7 11.2l.3 7.6M12 11.2v7.6M15.3 11.2l-.3 7.6" fill="none"/>';
const speaker = '<path d="M2.5 8.6h4l5-4.8v15l-5-4.8h-4z" fill="@ink"/>';
const band = '<path d="M5.5 12.2h13v6.3h-13z" fill="@accent"/>';

// Drawn on a sheet of paper, see sheet().
const papers = new Map(Object.entries({
    "text-x-generic": '<path d="M8.5 11h7M8.5 14h7M8.5 17h4" fill="none"/>',
    "text-x-script": '<path d="M10.2 11.5l-2.5 2.5 2.5 2.5M13.8 11.5l2.5 2.5-2.5 2.5" fill="none"/>',
    "text-html": band + '<path d="M7 13.6l.8 3.5 1-2.6 1 2.6.8-3.5M14 13.6h-1.8v3.5H14M12.2 15.3h1.6M15.6 13.6v3.5h1a.9.9 0 0 0 0-1.8h-1 .8a.85.85 0 0 0 0-1.7z" fill="none" stroke="@onaccent" stroke-width=".55"/>',
    "application-pdf": band + '<path d="M7.7 17.1v-3.5h1a1 1 0 0 1 0 2h-1M11 13.6v3.5h.5a1.75 1.75 0 0 0 0-3.5zM16.5 13.6h-1.9v3.5M14.6 15.4h1.6" fill="none" stroke="@onaccent" stroke-width=".55"/>',
    "audio-x-generic": '<path d="M10.3 17.3v-6l4.4-1v6" fill="none"/><circle cx="9" cy="17.3" r="1.3" fill="@accent"/><circle cx="13.4" cy="16.3" r="1.3" fill="@accent"/>',
    "font-x-generic": '<path d="M8 16.6l1.9-5 1.9 5M8.6 15h2.6M16 13.4v3.2" fill="none"/><circle cx="14.6" cy="15" r="1.4" fill="none"/>',
    "x-office-spreadsheet": '<path d="M8.3 10.5h7.4v2.3H8.3z" fill="@accent"/><path d="M8.3 10.5h7.4V18H8.3zM8.3 15.4h7.4M12 10.5V18" fill="none"/>',
    "unknown": '<path d="M10 12.2a2 2 0 1 1 3 1.7q-1 .6-1 1.6M12 17.6v.1" fill="none"/>'
}));

const drawings = new Map(Object.entries({
    "folder": folder + '<path d="M2.5 10.7h19"/>',
    "folder-code": folder + '<path d="M9.8 10.8L7.3 13.3l2.5 2.5M14.2 10.8l2.5 2.5-2.5 2.5" fill="none"/>',
    "folder-documents": folder + '<path d="M9 9.8h6v7H9z"/><path d="M10.7 12.2h2.6M10.7 14.4h2.6" fill="none"/>',
    "folder-download": folder + '<path d="M12 10v5.5M9.5 13.2l2.5 2.5 2.5-2.5" fill="none"/>',
    "folder-favorites": folder + '<path d="M12 9.8l1.1 2.3 2.5.3-1.8 1.8.4 2.5-2.2-1.2-2.2 1.2.4-2.5-1.8-1.8 2.5-.3z"/>',
    "folder-music": folder + '<path d="M10.3 16.2v-5l4-1v5" fill="none"/><circle cx="9.2" cy="16.2" r="1.1"/><circle cx="13.2" cy="15.2" r="1.1"/>',
    "folder-pictures": folder + '<path d="M7.5 16.5l3-3.5 2.5 2.5 1.5-1.5 2.5 2.5" fill="none"/><circle cx="14.5" cy="11" r=".9"/>',
    "folder-videos": folder + '<path d="M10 10l5.2 3.3-5.2 3.3z"/>',
    "user-home": folder + '<path d="M8.5 13.4L12 10l3.5 3.4M9.5 12.6v4.2h5v-4.2" fill="none"/>',

    "application-epub+zip": '<path d="M12 6.5Q9 4.5 3 4.8v13.4q6-.3 9 1.8 3-2.1 9-1.8V4.8q-6-.3-9 1.7z"/><path d="M12 6.5V20" fill="none"/><path d="M15.5 5v6l1.5-1.2 1.5 1.2V4.8z" fill="@accent"/>',
    "application-x-cd-image": disc,
    "application-x-executable": panel + '<path d="M2.5 8.5h19M6.5 11.7l2.6 2.3-2.6 2.3M11.5 16.3h5" fill="none"/>',
    "application-x-rpm": '<path d="M12 2.8l8 4.3v9.8l-8 4.3-8-4.3V7.1z"/><path d="M4 7.1l8 4.3 8-4.3-8-4.3z" fill="@accent"/><path d="M12 11.4v9.8" fill="none"/>',
    "image-x-generic": panel + '<path d="M2.5 16l5-5 5 5 3.2-3.2 5.8 5V18q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5z" fill="@accent"/><circle cx="16.3" cy="8.6" r="1.6"/>',
    "message-rfc822": '<rect x="2.5" y="5" width="19" height="14" rx="1.5"/><path d="M3 6l9 7 9-7" fill="@accent"/>',
    "package-x-generic": '<path d="M4 9h16v9.5q0 1.5-1.5 1.5h-13Q4 20 4 18.5z"/><rect x="2.5" y="4.5" width="19" height="4.5" rx="1.2" fill="@accent"/><path d="M9.5 12.5h5" fill="none"/>',
    "video-x-generic": '<rect x="2.5" y="5" width="19" height="14" rx="1.5"/><path d="M6 5v14M18 5v14M2.5 9.7H6M2.5 14.3H6M18 9.7h3.5M18 14.3h3.5" fill="none"/><path d="M10.3 9.5l4 2.5-4 2.5z" fill="@accent"/>',
    "x-office-presentation": '<path d="M12 16.5v2M8 21.5l4-3 4 3" fill="none"/><rect x="3.5" y="4.5" width="17" height="12" rx="1"/><path d="M2.5 4.5h19" fill="none"/><path d="M7 13.5v-3h2.5v3zM10.8 13.5v-5h2.5v5zM14.6 13.5V7.3h2.5v6.2z" fill="@accent"/>',

    "applications-other": folder + '<path d="M8.2 10h3v3h-3zM12.8 10h3v3h-3zM8.2 14.4h3v3h-3zM12.8 14.4h3v3h-3z"/>',
    "audio-volume-high": speaker + '<path d="M14.8 8.3a4.4 4.4 0 0 1 0 6M17.7 5.2a8.6 8.6 0 0 1 0 12.2" fill="none" stroke-width="1.8"/>',
    "audio-volume-low": speaker + '<path d="M14.8 8.3a4.4 4.4 0 0 1 0 6" fill="none" stroke-width="1.8"/>',
    "audio-volume-muted": speaker + '<path d="M15.2 8.6l5.4 5.4M20.6 8.6l-5.4 5.4" fill="none" stroke-width="1.8"/>',
    "drive-harddisk": boxes + '<rect x="5.2" y="11.6" width="7.1" height="3.4" rx=".7" fill="@accent"/><path d="M6.6 18.3h4.3" fill="none"/>',
    "drive-removable-media": boxes + '<path d="M7 11.3h3.5v2.2H7zM6 13.5h5.5V18q0 1.2-1.2 1.2H7.2Q6 19.2 6 18z" fill="@accent"/>',
    "media-flash": boxes + '<path d="M5.5 12.2q0-.9.9-.9h3.4l2.2 2.2v4.8q0 .9-.9.9H6.4q-.9 0-.9-.9z" fill="@accent"/><path d="M7.2 13v1.5M8.7 13v1.5" fill="none"/>',
    "media-floppy": '<path d="M4 2.5h13.3l4.2 4.2V20q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5V4q0-1.5 1.5-1.5z" fill="@accent"/><path d="M7.5 2.5H16v5.3q0 .7-.7.7H8.2q-.7 0-.7-.7z"/><path d="M6 21.5v-7.3Q6 13 7.2 13h9.6q1.2 0 1.2 1.2v7.3z"/><path d="M13.2 4.4v2.2M8.8 15.9h6.4M8.8 18.6h6.4" fill="none"/>',
    "media-optical": disc,
    "network-workgroup": '<path d="M12 9.5v4M5.5 15.5v-2h13v2" fill="none"/><rect x="8.5" y="3.5" width="7" height="6" rx="1.3" fill="@accent"/><rect x="2.5" y="15.5" width="6" height="5" rx="1.3"/><rect x="15.5" y="15.5" width="6" height="5" rx="1.3"/>',
    "user-trash": bin + '<path d="M9.6 5.7V4.2q0-1 1-1h2.8q1 0 1 1v1.5" fill="none"/><path d="M3.7 7.3q0-1.7 2-1.7h12.6q2 0 2 1.7 0 1.2-1.1 1.2H4.8q-1.1 0-1.1-1.2z" fill="@accent"/>',
    "user-trash-full": '<path d="M6.5 8.5L5.8 4.6l4-1.1 1.2 5zM10.5 8.5l1.2-6 5.3 1.6-1 4.4z"/><path d="M13.3 5.3l1.8.5" fill="none"/>' + bin + '<path d="M3.7 8.5h16.6" fill="none"/>'
}));

// Small signs in the lower left corner of an icon.
const emblems = new Map(Object.entries({
    "link": '<circle cx="6" cy="18" r="4.5"/><path d="M4.2 19.8l3.6-3.6M5.2 16.2h2.6v2.6" fill="none"/>',
    "lock": '<path d="M3.8 16.5V15a2.2 2.2 0 0 1 4.4 0v1.5" fill="none"/><rect x="2.5" y="16.5" width="7" height="5" rx="1"/>'
}));

// One sheet has a folded corner; two or three lie in a stack, the front one with a curled corner.
function sheet(marks, sheets) {
    if (sheets < 2)
        return '<path d="M5.5 4q0-1.5 1.5-1.5h7.5l4 4V20q0 1.5-1.5 1.5H7q-1.5 0-1.5-1.5z"/><path d="M14.5 2.5v2.7q0 1.3 1.3 1.3h2.7" fill="none"/>' + marks;
    const at = sheets > 2 ? 0 : 1; // the stack stays in the middle of the square
    let stack = "";
    for (let n = Math.min(sheets, 3) - 1; n > 0; n--)
        stack += `<rect x="${3.5 + 2 * n}" y="${2.5 + 2 * n}" width="12" height="16" rx="1.5"/>`;
    return `<g transform="translate(${at} ${at})">${stack}<path d="M5 2.5h9q1.5 0 1.5 1.5v11L12 18.5H5q-1.5 0-1.5-1.5V4q0-1.5 1.5-1.5z"/>`
        + `<g transform="translate(-1.58 -2) scale(.923)">${marks}</g><path d="M15.5 15h-2.2q-1.3 0-1.3 1.3v2.2z" fill="@accent"/></g>`;
}

/** Returns the names of all icons. */
function names() {
    return [...drawings.keys(), ...papers.keys()];
}

/** Tells whether there is an icon of this name. */
function has(name) {
    return drawings.has(name) || papers.has(name);
}

/**
 * Returns an icon as an SVG document of `pixels` by `pixels`, or the "unknown"
 * icon for a name that has none. `colours` has ink, paper, accent and onaccent.
 * The outline is a whole number of pixels wide and lies on whole pixels when
 * `pixels` is a multiple of 48.
 */
function svg(name, pixels, sheets, emblem, colours) {
    const unit = pixels / 24, line = Math.max(1, Math.round(0.75 * unit));
    const shift = line % 2 / 2 / unit;
    const inside = (drawings.get(name) ?? sheet(papers.get(name) ?? papers.get("unknown"), sheets)) + (emblems.get(emblem) ?? "");
    return `<svg xmlns="http://www.w3.org/2000/svg" width="${pixels}" height="${pixels}" viewBox="0 0 24 24">`
        + `<g transform="translate(${shift} ${shift})" fill="@paper" stroke="@ink" stroke-width="${line / unit}" stroke-linejoin="round" stroke-linecap="round">${inside}</g></svg>`
            .replace(/@(\w+)/g, (word, colour) => colours[colour]);
}
