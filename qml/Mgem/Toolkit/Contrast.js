// SPDX-License-Identifier: GPL-3.0-or-later
// How well colours can be told apart. Colours are "#rrggbb".
.pragma library

/** Returns how light a colour looks, from 0 to 1, as the web's accessibility rules (WCAG) have it. */
function lightness(colour) {
    // A color of Qt's is written the same way, with its alpha before the rest where it has one.
    const hex = String(colour).slice(-6);
    const [red, green, blue] = [0, 2, 4].map(at => parseInt(hex.slice(at, at + 2), 16) / 255)
        .map(value => value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4));
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
}

/** Returns how well one colour can be read on another, from 1 to 21. */
function contrast(first, second) {
    const a = lightness(first) + 0.05, b = lightness(second) + 0.05;
    return Math.max(a, b) / Math.min(a, b);
}

/** Whether a colour that lies beside another can hardly be told from it. */
function faint(colour, beside) {
    return contrast(colour, beside) < 1.3;
}

/** Returns the ink or the paper of a theme, whichever is easier to read on a colour. */
function readableOn(colour, colours) {
    return contrast(colours.ink, colour) >= contrast(colours.paper, colour) ? colours.ink : colours.paper;
}
