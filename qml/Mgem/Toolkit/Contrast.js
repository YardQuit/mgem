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

/**
 * Returns the ink or the paper of a theme, whichever is easier to read on a colour, or black or white where
 * neither has the 4.5 to 1 that text needs.
 */
function readableOn(colour, colours) {
    const better = (one, other) => contrast(one, colour) >= contrast(other, colour) ? one : other;
    const own = better(colours.ink, colours.paper);
    return contrast(own, colour) >= 4.5 ? own : better("#000000", "#ffffff");
}

/** Returns the colour that lies between two others, at 0 the first and at 1 the second. */
function mix(first, second, share) {
    const parts = colour => [1, 3, 5].map(at => parseInt(colour.slice(at, at + 2), 16));
    const a = parts(first), b = parts(second);
    return "#" + a.map((value, i) => Math.round(value + (b[i] - value) * share).toString(16).padStart(2, "0")).join("");
}

/** Whether these are the colours of a dark theme. */
function isDark(colours) {
    return lightness(colours.paper) < lightness(colours.ink);
}

/** Returns the colour, moved towards the ink as far as text on the paper needs. */
function readable(colour, colours, wanted) {
    for (let share = 0; share < 1; share += 0.05) {
        const found = mix(colour, colours.ink, share);
        if (contrast(found, colours.paper) >= wanted)
            return found;
    }
    return colours.ink;
}
