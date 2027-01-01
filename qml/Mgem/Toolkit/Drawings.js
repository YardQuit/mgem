// SPDX-License-Identifier: GPL-3.0-or-later
// MGEM's icons as line drawings on a square of 24 by 24. Icon.qml shows them.
//
// A drawing is SVG markup. Shapes are paper with an ink outline unless they say
// otherwise; the words @ink, @paper, @accent and @onaccent stand for the theme's
// colours. For what is drawn over the accent there are @mark, a line in the ink, or
// in the paper where the accent is too close to the ink for it to be seen, and
// @ontile, a shape in the paper, or in the ink where the paper is lost on it. A
// drawing that must lie on whole pixels at every size is a function instead: it is
// given the size and the width of a line, both in pixels, and draws in them.
// Names follow the freedesktop icon naming specification and the shared MIME
// database where these have one.
.pragma library
.import "Contrast.js" as Contrast
.import "Faces.js" as Faces

const folder = '<path d="M2.5 18V6.5q0-1.5 1.5-1.5h4.6l2.2 2.3H20q1.5 0 1.5 1.5V18q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5z" fill="@accent"/>';
const panel = '<path d="M4 4.5h16q1.5 0 1.5 1.5v12q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5V6q0-1.5 1.5-1.5z"/>';
const boxes = '<path d="M8.5 5.5q0-1.5 1.5-1.5h4.4l1-1.4h3.2l1 1.4q1.4.1 1.4 1.5V15q0 1.5-1.5 1.5H10q-1.5 0-1.5-1.5z"/>'
    + '<path d="M5.5 8q0-1.5 1.5-1.5h1l1-1.4h3.2l1 1.4h3.3Q18 6.5 18 8v9.5q0 1.5-1.5 1.5H7q-1.5 0-1.5-1.5z" fill="@accent"/>'
    + '<path d="M2.5 10.5Q2.5 9 4 9h9.5q1.5 0 1.5 1.5V20q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5z"/>';
const disc = '<circle cx="12" cy="12" r="9.5"/><path d="M12 5.5A6.5 6.5 0 0 1 18.5 12M12 18.5A6.5 6.5 0 0 1 5.5 12" fill="none"/>'
    + '<circle cx="12" cy="12" r="2.8" fill="@accent"/>';
const bin = '<path d="M5.4 8.5l.8 11.5q.1 1.5 1.6 1.5h8.4q1.5 0 1.6-1.5l.8-11.5z"/><path d="M8.7 11.2l.3 7.6M12 11.2v7.6M15.3 11.2l-.3 7.6" fill="none"/>';
const speaker = '<path d="M2.5 8.6h4l5-4.8v15l-5-4.8h-4z" fill="@ink"/>';
const bell = '<path d="M3.5 17.3L6 14V9.5a6 6 0 0 1 12 0V14l2.5 3.3z" ';
const clapper = '<path d="M9.5 19.2a2.5 2.5 0 0 0 5 0z" fill="@ink"';
const barBell = bell + 'fill="none" stroke-width="1.8"/>' + clapper + ' stroke="none"/>';
const frontWindow = '<path d="M2.5 9.5Q2.5 8 4 8h11.5Q17 8 17 9.5v9q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5zM2.5 11.8H17" fill="none" stroke-width="1.8"/>';
const band = '<path d="M5.5 12.2h13v6.3h-13z" fill="@accent"/>';

// The network in the menu bar. Wi-Fi is a fan that is filled from below as far as the signal reaches, and a mark lies
// over it for what else there is to say.
function sector(radius) {
    const side = radius * Math.SQRT1_2, y = 20.5 - side;
    return `M12 20.5L${12 - side} ${y}A${radius} ${radius} 0 0 1 ${12 + side} ${y}Z`;
}
const fan = reach => `<path d="${sector(15.5)}" fill="none" stroke-width="1.2"/>`
    + (reach ? `<path d="${sector(reach)}" fill="@ink" stroke="none"/>` : "");
const halo = '<circle cx="17.3" cy="17.5" r="6" fill="@paper" stroke="none"/>';
const slash = 'M3.5 3.5l17.5 17.5';
const network = {
    "strong": fan(15.5),
    "middle": fan(11),
    "weak": fan(6.8),
    // The socket in the side of a computer.
    "cable": '<path d="M3 4.5h18v11.5h-3.5v3.5h-11V16H3z" fill="none" stroke-width="1.9"/>'
        + '<path d="M8 5v4.5M10.7 5v4.5M13.3 5v4.5M16 5v4.5" fill="none" stroke-width="1.4"/>',
    "nothing": fan(0) + halo + '<path d="M14.5 14.5l6 6M20.5 14.5l-6 6" fill="none" stroke-width="2.2"/>',
    "connecting": fan(0) + '<rect x="11.4" y="16" width="12.2" height="7" fill="@paper" stroke="none"/>'
        + [13.8, 17.8, 21.8].map(x => `<circle cx="${x}" cy="19.6" r="1.5" fill="@ink" stroke="none"/>`).join(""),
    "login": fan(15.5) + halo + '<circle cx="17.5" cy="17.5" r="5.2" fill="@ink" stroke="none"/>'
        + '<path d="M17.5 14.4v3.6" fill="none" stroke="@paper" stroke-width="1.9"/>'
        + '<circle cx="17.5" cy="20.5" r="1.1" fill="@paper" stroke="none"/>',
    "off": fan(0) + `<path d="${slash}" fill="none" stroke="@paper" stroke-width="5.4"/>`
        + `<path d="${slash}" fill="none" stroke-width="2.1"/>`
};

// Bluetooth in the menu bar: its sign alone while it is on, struck through while it is off, and in a filled capsule
// while a device is connected.
const rune = 'M6.5 7.5L17 16l-5 4.5v-17L17 8 6.5 16.5';
const runeLine = `<path d="${rune}" fill="none" stroke-width="2"/>`;
const bluetooth = {
    "off": runeLine + `<path d="${slash}" fill="none" stroke="@paper" stroke-width="5.4"/>`
        + `<path d="${slash}" fill="none" stroke-width="2.1"/>`,
    "on": runeLine,
    "connected": '<rect x="3.5" y="0.5" width="17" height="23" rx="8.5" fill="@ink" stroke="none"/>'
        + '<path d="M8 8.6l8 6.8-4 3.6V5l4 3.6-8 6.8" fill="none" stroke="@paper" stroke-width="1.9"/>'
};

// What a device is, before its name in the menu of Bluetooth.
const device = {
    "headphones": '<path d="M4 15v-2a8 8 0 0 1 16 0v2" fill="none" stroke-width="1.9"/>'
        + '<path d="M3.5 13.5h4.5v7H3.5zM16 13.5h4.5v7H16z" fill="@ink" stroke="none"/>',
    "headset": '<path d="M4 13v-1a8 8 0 0 1 16 0v1" fill="none" stroke-width="1.9"/>'
        + '<path d="M3.5 11.5h4.5v6.5H3.5zM16 11.5h4.5v6.5H16z" fill="@ink" stroke="none"/>'
        + '<path d="M18.5 18q0 3.5-6 3.5" fill="none" stroke-width="1.8"/>',
    "speaker": '<rect x="5.5" y="2.5" width="13" height="19" rx="1.5" fill="none" stroke-width="1.8"/>'
        + '<circle cx="12" cy="14.5" r="3.8" fill="none" stroke-width="1.8"/>'
        + '<circle cx="12" cy="7" r="1.6" fill="@ink" stroke="none"/>',
    "keyboard": '<rect x="2" y="6" width="20" height="12.5" rx="1.5" fill="none" stroke-width="1.8"/>'
        + '<path d="M5.5 10h2M11 10h2M16.5 10h2M7 14.5h10" fill="none" stroke-width="1.8"/>',
    "mouse": '<rect x="6" y="2.5" width="12" height="19" rx="6" fill="none" stroke-width="1.8"/>'
        + '<path d="M12 6v4.5" fill="none" stroke-width="2"/>',
    "gaming": '<path d="M7 7h10a5 5 0 0 1 5 5l-.5 6q-2.5 2-5-3h-9q-2.5 5-5 3L2 12a5 5 0 0 1 5-5z" fill="none" '
        + 'stroke-width="1.8"/><path d="M7.5 9.8v4M5.5 11.8h4M16 11.8h2" fill="none" stroke-width="1.6"/>',
    "phone": '<rect x="6.5" y="2" width="11" height="20" rx="2" fill="none" stroke-width="1.8"/>'
        + '<path d="M10.5 18.5h3" fill="none" stroke-width="1.8"/>',
    "computer": '<path d="M5 5h14v10.5H5zM2 19h20" fill="none" stroke-width="1.8"/>'
};

// The rod that turns a wheel, and a game pad with a face: each is drawn in colour and in ink alone.
const rod = 'M5.67 16.49L12.06 10.11A3.8 3.8 0 1 1 13.89 11.94L7.51 18.33A2.6 2.6 0 1 1 5.67 16.49z';
const pad = 'M7.5 4.5q1.4 0 2 1.3h5q.6-1.3 2-1.3 2.7 0 3.6 2.9 1.4 4.3 1.4 8.6 0 3.5-2.6 3.5-1.7 0-3-2.6-3.9 1-7.8 0-1.3 2.6-3 2.6-2.6 0-2.6-3.5 0-4.3 1.4-8.6.9-2.9 3.6-2.9z';
const eyes = 'M6.6 10.5a1.8 2 0 1 0 3.6 0 1.8 2 0 1 0-3.6 0zM13.8 10.5a1.8 2 0 1 0 3.6 0 1.8 2 0 1 0-3.6 0z';

// What is drawn over the accent in each of these words: the first colour, or the second where the first is told from
// the accent by less than the figure.
const overAccent = { mark: ["ink", "paper", 2], ontile: ["paper", "ink", 2.2] };

// MGEM's stone, a cut stone made of six title lines, designed on a square of 64 with the lines 8 apart and two thirds
// of that thick. In a square of `pixels` it takes `share` of the size it has alone, `down` units of 64 lower. The
// lines are a whole number of pixels thick and apart, so its size goes in steps.
function stone(colour, pixels, share, down) {
    const step = Math.max(2, Math.min(Math.round(share * pixels / 8), Math.floor(share * pixels / 7)));
    const scale = step / 8, thick = Math.max(1, Math.round(step * 2 / 3)) / scale;
    const left = Math.round(pixels / 2 - 32 * scale), top = Math.round(pixels / 2 - 32 * scale + down * pixels / 64);
    // Widest at 26, narrower above to the table and below to the tip.
    const side = y => y <= 26 ? 18 - 14 * (y - 8) / 18 : 4 + 28 * (y - 26) / 32;
    let path = "";
    for (let y = 8; y < 56; y += 8) {
        const heights = y < 26 && y + thick > 26 ? [y, 26, y + thick] : [y, y + thick];
        const corners = heights.map(h => [64 - side(h), h]).concat(heights.reverse().map(h => [side(h), h]));
        path += "M" + corners.map(([x, h]) => `${left + x * scale} ${top + h * scale}`).join("L") + "Z";
    }
    return `<path d="${path}" fill="${colour}" stroke="none"/>`;
}

// The stone on a tile in the accent, where MGEM stands among icons.
function stoneTile(pixels, line) {
    const edge = Math.round(pixels / 32 - line / 2) + line / 2, side = pixels - 2 * edge;
    return `<rect x="${edge}" y="${edge}" width="${side}" height="${side}" rx="${pixels * 13 / 64}" fill="@accent"/>`
        + stone("@ontile", pixels, 0.75, 1);
}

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
    "folder": folder + '<path d="M2.5 10.7h19" stroke="@mark"/>',
    "folder-code": folder + '<path d="M9.8 10.8L7.3 13.3l2.5 2.5M14.2 10.8l2.5 2.5-2.5 2.5" fill="none" stroke="@mark"/>',
    "folder-documents": folder + '<path d="M9 9.8h6v7H9z"/><path d="M10.7 12.2h2.6M10.7 14.4h2.6" fill="none"/>',
    "folder-download": folder + '<path d="M12 10v5.5M9.5 13.2l2.5 2.5 2.5-2.5" fill="none" stroke="@mark"/>',
    "folder-favorites": folder + '<path d="M12 9.8l1.1 2.3 2.5.3-1.8 1.8.4 2.5-2.2-1.2-2.2 1.2.4-2.5-1.8-1.8 2.5-.3z"/>',
    "folder-music": folder + '<path d="M10.3 16.2v-5l4-1v5" fill="none" stroke="@mark"/><circle cx="9.2" cy="16.2" r="1.1"/><circle cx="13.2" cy="15.2" r="1.1"/>',
    "folder-pictures": folder + '<path d="M7.5 16.5l3-3.5 2.5 2.5 1.5-1.5 2.5 2.5" fill="none" stroke="@mark"/><circle cx="14.5" cy="11" r=".9"/>',
    "folder-videos": folder + '<path d="M10 10l5.2 3.3-5.2 3.3z"/>',
    "user-home": folder + '<path d="M8.5 13.4L12 10l3.5 3.4M9.5 12.6v4.2h5v-4.2" fill="none" stroke="@mark"/>',

    "application-epub+zip": '<path d="M12 6.5Q9 4.5 3 4.8v13.4q6-.3 9 1.8 3-2.1 9-1.8V4.8q-6-.3-9 1.7z"/><path d="M12 6.5V20" fill="none"/><path d="M15.5 5v6l1.5-1.2 1.5 1.2V4.8z" fill="@accent"/>',
    "application-x-cd-image": disc,
    "application-x-executable": panel + '<path d="M2.5 8.5h19M6.5 11.7l2.6 2.3-2.6 2.3M11.5 16.3h5" fill="none"/>',
    "application-x-rpm": '<path d="M12 2.8l8 4.3v9.8l-8 4.3-8-4.3V7.1z"/><path d="M4 7.1l8 4.3 8-4.3-8-4.3z" fill="@accent"/><path d="M12 11.4v9.8" fill="none"/>',
    "image-x-generic": panel + '<path d="M2.5 16l5-5 5 5 3.2-3.2 5.8 5V18q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5z" fill="@accent"/><circle cx="16.3" cy="8.6" r="1.6"/>',
    "message-rfc822": '<rect x="2.5" y="5" width="19" height="14" rx="1.5"/><path d="M3 6l9 7 9-7" fill="@accent"/>',
    "package-x-generic": '<path d="M4 9h16v9.5q0 1.5-1.5 1.5h-13Q4 20 4 18.5z"/><rect x="2.5" y="4.5" width="19" height="4.5" rx="1.2" fill="@accent"/><path d="M9.5 12.5h5" fill="none"/>',
    "video-x-generic": '<rect x="2.5" y="5" width="19" height="14" rx="1.5"/><path d="M6 5v14M18 5v14M2.5 9.7H6M2.5 14.3H6M18 9.7h3.5M18 14.3h3.5" fill="none"/><path d="M10.3 9.5l4 2.5-4 2.5z" fill="@accent"/>',
    "x-office-presentation": '<path d="M12 16.5v2M8 21.5l4-3 4 3" fill="none"/><rect x="3.5" y="4.5" width="17" height="12" rx="1"/><path d="M2.5 4.5h19" fill="none"/><path d="M7 13.5v-3h2.5v3zM10.8 13.5v-5h2.5v5zM14.6 13.5V7.3h2.5v6.2z" fill="@accent"/>',

    "applets-screenshooter": panel + '<path d="M7.5 9.5h9v5h-9z" fill="@accent" stroke="none"/>'
        + '<path d="M6 10.5V8h2.5M15.5 8H18v2.5M18 13.5V16h-2.5M8.5 16H6v-2.5" fill="none"/>',
    "applications-other": folder + '<path d="M8.2 10h3v3h-3zM12.8 10h3v3h-3zM8.2 14.4h3v3h-3zM12.8 14.4h3v3h-3z"/>',
    "audio-volume-high": speaker + '<path d="M14.8 8.3a4.4 4.4 0 0 1 0 6M17.7 5.2a8.6 8.6 0 0 1 0 12.2" fill="none" stroke-width="1.8"/>',
    "audio-volume-low": speaker + '<path d="M14.8 8.3a4.4 4.4 0 0 1 0 6" fill="none" stroke-width="1.8"/>',
    "audio-volume-muted": speaker + '<path d="M15.2 8.6l5.4 5.4M20.6 8.6l-5.4 5.4" fill="none" stroke-width="1.8"/>',
    "color-picker": '<g transform="translate(12.6 11.4) rotate(45)"><path d="M-2.2 0h4.4v7.6L0 11.2l-2.2-3.6z"/>'
        + '<rect x="-2.7" y="-10.5" width="5.4" height="9" rx="2.7" fill="@accent"/><rect x="-4.4" y="-2.8" width="8.8" height="2.8" rx="1"/></g>',
    "drive-harddisk": boxes + '<rect x="5.2" y="11.6" width="7.1" height="3.4" rx=".7" fill="@accent"/><path d="M6.6 18.3h4.3" fill="none"/>',
    "drive-removable-media": boxes + '<path d="M7 11.3h3.5v2.2H7zM6 13.5h5.5V18q0 1.2-1.2 1.2H7.2Q6 19.2 6 18z" fill="@accent"/>',
    "media-flash": boxes + '<path d="M5.5 12.2q0-.9.9-.9h3.4l2.2 2.2v4.8q0 .9-.9.9H6.4q-.9 0-.9-.9z" fill="@accent"/><path d="M7.2 13v1.5M8.7 13v1.5" fill="none"/>',
    "media-floppy": '<path d="M4 2.5h13.3l4.2 4.2V20q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5V4q0-1.5 1.5-1.5z" fill="@accent"/><path d="M7.5 2.5H16v5.3q0 .7-.7.7H8.2q-.7 0-.7-.7z"/><path d="M6 21.5v-7.3Q6 13 7.2 13h9.6q1.2 0 1.2 1.2v7.3z"/><path d="M13.2 4.4v2.2M8.8 15.9h6.4M8.8 18.6h6.4" fill="none"/>',
    "media-optical": disc,
    "network-workgroup": '<path d="M12 9.5v4M5.5 15.5v-2h13v2" fill="none"/><rect x="8.5" y="3.5" width="7" height="6" rx="1.3" fill="@accent"/><rect x="2.5" y="15.5" width="6" height="5" rx="1.3"/><rect x="15.5" y="15.5" width="6" height="5" rx="1.3"/>',
    "user-trash": bin + '<path d="M9.6 5.7V4.2q0-1 1-1h2.8q1 0 1 1v1.5" fill="none"/><path d="M3.7 7.3q0-1.7 2-1.7h12.6q2 0 2 1.7 0 1.2-1.1 1.2H4.8q-1.1 0-1.1-1.2z" fill="@accent"/>',
    "user-trash-full": '<path d="M6.5 8.5L5.8 4.6l4-1.1 1.2 5zM10.5 8.5l1.2-6 5.3 1.6-1 4.4z"/><path d="M13.3 5.3l1.8.5" fill="none"/>' + bin + '<path d="M3.7 8.5h16.6" fill="none"/>',

    "dialog-password": '<g transform="translate(8.3 8.3) rotate(45)"><path d="M4-1.6h12.4L18 0l-1.6 1.6H15v2.7h-2.7V1.6h-1.5v2.2H8.1V1.6H4z"/>'
        + '<circle r="5.8" fill="@accent"/><circle cx="-1.8" r="1.7"/></g>',
    "network-vpn": '<circle cx="11" cy="11" r="8.5"/><path d="M2.5 11h17" fill="none"/><ellipse cx="11" cy="11" rx="3.8" ry="8.5" fill="none"/>'
        + '<path d="M13.5 15v-1.8a3 3 0 0 1 6 0V15z"/><rect x="11.5" y="14.5" width="10" height="7" rx="1.2" fill="@accent"/><path d="M16.5 17.2v1.6" fill="none"/>',
    "preferences-desktop-keyboard-shortcuts": '<rect x="2.5" y="5.5" width="19" height="13" rx="1.5"/><path d="M9.5 8h3v3h-3zM14 8h5v3h-5zM12 13h7v3h-7z"/><path d="M5 8h3v3H5zM5 13h5.5v3H5z" fill="@accent"/>',
    "preferences-desktop-remote-desktop": '<path d="M12 16.5v4M7.5 20.5h9" fill="none"/><rect x="2.5" y="3.5" width="19" height="13" rx="1.5"/>'
        + '<path d="M12 11.5v2.3M9.5 13.8h5" fill="none"/><rect x="7.5" y="6" width="9" height="5.5" rx="1" fill="@accent"/>',
    "preferences-security-firewall": '<rect x="2.5" y="4.5" width="19" height="16" rx="1"/><path d="M2.5 8.5h19M2.5 12.5h19M2.5 16.5h19M9 4.5v4M16 4.5v4M5.5 8.5v4M12.5 8.5v4M9 12.5v4M5.5 16.5v4" fill="none"/>'
        + '<path d="M15.6 8.3q.3 2.6 2.9 4.9 2.5 2.2 2.5 4.2a4.8 4.1 0 0 1-9.6 0q0-2.2 1.7-3.6.2 1.3 1.3 1.7-.4-4 1.2-7.2z" fill="@accent"/>',
    "preferences-system": '<rect x="2.5" y="3.5" width="19" height="17" rx="1.5"/><path d="M5.5 7.5h13M5.5 12h13M5.5 16.5h13" fill="none"/>'
        + '<path d="M13.5 6h2.5v3h-2.5zM7.5 10.5H10v3H7.5zM11.5 15H14v3h-2.5z" fill="@accent"/>',
    "preferences-system-bluetooth": '<rect x="5" y="2.5" width="14" height="19" rx="7" fill="@accent"/><path d="M8.6 8.8l6.4 6.4-3 3V5.8l3 3-6.4 6.4" fill="none" stroke="@mark"/>',
    "preferences-system-notifications": bell + 'fill="@accent"/>' + clapper + '/>',
    "preferences-system-windows": '<rect x="2.5" y="4.5" width="19" height="15" rx="1.5"/><path d="M10 4.5h5v15h-5z" fill="@accent"/><path d="M2.5 8.5h19" fill="none"/>',
    "preferences-system-login": '<path d="M14 16.5v4M9.5 20.5h9" fill="none"/><rect x="6.5" y="3.5" width="15" height="13" rx="1.5"/><path d="M15.5 13h3.5" fill="none"/>'
        + '<path d="M2 8.3h6V5.5l5.2 4.5L8 14.5v-2.8H2z" fill="@accent"/>',
    "preferences-system-users": '<circle cx="16" cy="7.7" r="3.2"/><path d="M12 19.5h9.5v-2q0-5-5.5-5-4 0-4 3z"/>'
        + '<circle cx="8.8" cy="8.2" r="3.7" fill="@accent"/><path d="M2.5 20.5v-2q0-5 6.3-5t6.3 5v2z" fill="@accent"/>',

    "utilities-terminal": panel + '<path d="M2.5 8.5h19V18q0 1.5-1.5 1.5H4q-1.5 0-1.5-1.5z" fill="@accent"/>'
        + '<path d="M6.5 11.5l2.6 2.3-2.6 2.3M11.5 16.1h5" fill="none" stroke="@onaccent"/>',

    "discord": `<path d="${pad}" fill="@accent"/><path d="${eyes}"/><path d="M9.5 14.3q2.5 1.4 5 0" fill="none"/>`,
    "steam": `<circle cx="13.5" cy="10.5" r="8" fill="@accent"/><path d="${rod}"/><circle cx="15.5" cy="8.5" r="1.6" fill="@accent"/>`,
    // In ink alone, for the menu bar.
    "discord-symbolic": `<path d="${pad}${eyes}" fill="@ink" fill-rule="evenodd" stroke="none"/>`,
    "steam-symbolic": `<path d="M5 10.5a8.5 8.5 0 1 0 17 0 8.5 8.5 0 1 0-17 0z${rod}M13.7 8.5a1.8 1.8 0 1 0 3.6 0 1.8 1.8 0 1 0-3.6 0z" fill="@ink" fill-rule="evenodd" stroke="none"/>`,

    // MGEM's logo: on its tile, and the stone alone, where MGEM names itself.
    "mgem-bell-symbolic": barBell,
    // With a dot for what is unread.
    "mgem-bell-unread-symbolic": barBell + '<circle cx="17.3" cy="6.2" r="5.6" fill="@paper" stroke="none"/>'
        + '<circle cx="17.3" cy="6.2" r="4" fill="@accent"/>',
    // It ends early, as a list has its mark right after it.
    "mgem-key-symbolic": '<path d="M2.3 12a3.2 3.2 0 1 0 6.4 0 3.2 3.2 0 1 0-6.4 0M8.7 12h7.5M13 12v3.4M16.2 12v2.6" fill="none" stroke-width="1.8"/>',
    // Two windows, one behind the other.
    "mgem-windows-symbolic": '<path d="M7 7.5V5.5Q7 4 8.5 4H20q1.5 0 1.5 1.5v8q0 1.5-1.5 1.5h-1.5" fill="none" stroke-width="1.8"/>' + frontWindow,
    // The same while some are hidden: the one behind is only dots.
    "mgem-windows-hidden-symbolic": '<path d="M7 7.5V5.5Q7 4 8.5 4H20q1.5 0 1.5 1.5v8q0 1.5-1.5 1.5h-1.5" fill="none" stroke-width="1.8" stroke-dasharray="1.2 3.2"/>'
        + frontWindow,
    // A screen that is shared, with an arrow out of it.
    "mgem-screen-symbolic": '<rect x="2.5" y="4" width="19" height="13" rx="1.5" fill="none" stroke-width="1.8"/>'
        + '<path d="M12 14V8M9 10.5L12 7.5l3 3M8 20.5h8" fill="none" stroke-width="1.8"/>',
    // Always red, as everywhere. The square says that a click stops it.
    "media-record-symbolic": '<circle cx="12" cy="12" r="9" fill="#d02020" stroke="none"/>'
        + '<path d="M8.5 8.5h7v7h-7z" fill="#ffffff" stroke="none"/>',
    "mgem": stoneTile,
    "mgem-symbolic": pixels => stone("@ink", pixels, 1, 0)
}));

for (const sign of Object.keys(bluetooth))
    drawings.set(`mgem-bluetooth-${sign}-symbolic`, bluetooth[sign]);
for (const kind of Object.keys(device))
    drawings.set(`mgem-device-${kind}-symbolic`, device[kind]);

for (const sign of Object.keys(network))
    drawings.set(`mgem-network-${sign}-symbolic`, network[sign]);

// Other names that programs ask for, and what is shown.
const aliases = new Map(Object.entries({
    "inode-directory": "folder", "folder-open": "folder", "folder-publicshare": "folder",
    "folder-templates": "folder", "folder-new": "folder", "user-desktop": "folder",
    "folder-downloads": "folder-download", "folder-images": "folder-pictures", "folder-image": "folder-pictures",
    "folder-sound": "folder-music", "folder-video": "folder-videos", "folder-development": "folder-code",
    "folder-home": "user-home", "x-office-document": "text-x-generic", "text-plain": "text-x-generic",
    "application-octet-stream": "unknown", "application-x-zerosize": "unknown", "drive-optical": "media-optical",
    "drive-harddisk-solidstate": "drive-harddisk", "drive-harddisk-system": "drive-harddisk",
    "folder-remote": "network-workgroup", "network-server": "network-workgroup",
    "bluetooth": "preferences-system-bluetooth", "preferences-bluetooth": "preferences-system-bluetooth",
    "mgem-bluetooth": "preferences-system-bluetooth", "mgem-firewall": "preferences-security-firewall",
    "mgem-picker": "color-picker", "mgem-screenshot": "applets-screenshooter",
    "mgem-layout": "preferences-system-windows", "mgem-notices": "preferences-system-notifications",
    "mgem-ssh": "preferences-system-login", "mgem-users": "preferences-system-users",
    "preferences-desktop": "preferences-system", "preferences-desktop-cryptography": "dialog-password",
    "preferences-desktop-keyboard-shortcut": "preferences-desktop-keyboard-shortcuts",
    "preferences-system-network-vpn": "network-vpn", "preferences-vpn": "network-vpn",
    "system-users": "preferences-system-users", "gliff": "preferences-desktop-remote-desktop",
    "com.discordapp.Discord": "discord", "com.valvesoftware.Steam": "steam"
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

/** Returns the names of all icons, without their aliases. */
function names() {
    return [...drawings.keys(), ...papers.keys()];
}

/** Tells whether there is an icon of this name or alias. */
function has(name) {
    return drawings.has(name) || papers.has(name) || aliases.has(name);
}

/**
 * Returns an icon as an SVG document of `pixels` by `pixels`, or the "unknown"
 * icon for a name that has none. `colours` has ink, paper, accent and onaccent,
 * and for the picture of an account the font of its letters.
 * The outline is a whole number of pixels wide and lies on whole pixels when
 * `pixels` is a multiple of 48, and in a drawing that is a function at every size.
 */
function svg(name, pixels, sheets, emblem, colours) {
    const drawn = aliases.get(name) ?? name;
    const unit = pixels / 24, line = Math.max(1, Math.round(0.75 * unit));
    const shift = line % 2 / 2 / unit;
    let shape = name.startsWith("face") ? (pixels, line) => Faces.tile(name, pixels, line)
        : drawings.get(drawn) ?? sheet(papers.get(drawn) ?? papers.get("unknown"), sheets);
    if (typeof shape === "function")
        shape = `<g transform="translate(${-shift} ${-shift}) scale(${1 / unit})" stroke-width="${line}">${shape(pixels, line)}</g>`;
    const inside = shape + (emblems.get(emblem) ?? "");
    return `<svg xmlns="http://www.w3.org/2000/svg" width="${pixels}" height="${pixels}" viewBox="0 0 24 24">`
        + `<g transform="translate(${shift} ${shift})" fill="@paper" stroke="@ink" stroke-width="${line / unit}" stroke-linejoin="round" stroke-linecap="round">${inside}</g></svg>`
            .replace(/@(\w+)/g, (word, colour) => {
                const [first, second, enough] = overAccent[colour] ?? [colour];
                return colours[enough && Contrast.contrast(colours[first], colours.accent) < enough ? second : first];
            });
}
