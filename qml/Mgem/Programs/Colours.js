// SPDX-License-Identifier: GPL-3.0-or-later
// Works out more colours from the few a theme has. Colours are "#rrggbb".
.pragma library

function parts(colour) {
    return [1, 3, 5].map(at => parseInt(colour.slice(at, at + 2), 16));
}

/** Returns the colour that lies between two others, at 0 the first and at 1 the second. */
function mix(first, second, share) {
    const a = parts(first), b = parts(second);
    return "#" + a.map((value, i) => Math.round(value + (b[i] - value) * share).toString(16).padStart(2, "0")).join("");
}

// How light a colour looks, from 0 to 1, as the web's accessibility rules (WCAG) have it.
function lightness(colour) {
    const [red, green, blue] = parts(colour).map(value => value / 255)
        .map(value => value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4));
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
}

/** Returns how well one colour can be read on another, from 1 to 21. */
function contrast(first, second) {
    const a = lightness(first) + 0.05, b = lightness(second) + 0.05;
    return Math.max(a, b) / Math.min(a, b);
}

/** Returns the ink or the paper of a theme, whichever is easier to read on a colour. */
function readableOn(colour, colours) {
    return contrast(colours.ink, colour) >= contrast(colours.paper, colour) ? colours.ink : colours.paper;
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

/**
 * Returns the 16 colours of a terminal: black, red, green, yellow, blue, magenta,
 * cyan and white, then their bright forms. Programs use the first and the last for
 * text as well as for backgrounds, so both can be told from the paper.
 */
function terminal(colours) {
    // Red, yellow, blue and magenta are those of the Ao theme, as Tuatara has them.
    const hues = isDark(colours) ? ["#fa7970", "#5fc97a", "#ffba00", "#6eb0ff", "#d2a8ff", "#53c2c9"]
        : ["#c5210f", "#1f7a35", "#946c00", "#0a66c2", "#7d2ae8", "#0b7285"];
    const bright = hues.map(hue => mix(hue, isDark(colours) ? "#ffffff" : "#000000", 0.2));
    const grey = [0.25, 0.7, 0.55, 0.9].map(share => mix(colours.paper, colours.ink, share));
    const [black, white, brightBlack, brightWhite] = isDark(colours) ? grey : [colours.ink, grey[2], grey[1], grey[2]];
    return [black, ...hues, white, brightBlack, ...bright, brightWhite]
        .map((colour, i) => i === 0 && isDark(colours) ? colour : readable(colour, colours, 4.5));
}
