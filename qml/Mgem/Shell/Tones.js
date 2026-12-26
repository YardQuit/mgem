// SPDX-License-Identifier: GPL-3.0-or-later
// What a picture needs to be shown in the colours of a theme.
.pragma library

/**
 * Returns the levels, `black` and `white` from 0 to 1, between which nearly all of a
 * picture lies. `data` has red, green, blue and opacity of each point, from 0 to 255.
 * A pale or dark picture then still uses all of the theme's colours.
 */
function levels(data) {
    const count = new Array(256).fill(0), points = Math.floor(data.length / 4);
    for (let i = 0; i < points * 4; i += 4)
        count[Math.round(0.299 * data[i] + 0.587 * data[i + 1] + 0.114 * data[i + 2])]++;
    const level = part => {
        let sum = 0, found = 0;
        while (found < 255 && (sum += count[found]) < part * points)
            found++;
        return found / 255;
    };
    const black = level(0.02), white = level(0.985);
    // A picture of one tone has no range to stretch.
    return points > 0 && white - black > 0.05 ? { black: black, white: white } : { black: 0, white: 1 };
}

/** Returns the colours for shadows, middle tones and highlights, from a theme's colours. */
function coloursOf(theme) {
    const brightness = colour => [1, 3, 5].reduce((sum, at) => sum + parseInt(colour.slice(at, at + 2), 16), 0);
    const isDark = brightness(theme.paper) < brightness(theme.ink);
    return { low: isDark ? theme.paper : theme.ink, middle: theme.desk, high: isDark ? theme.ink : theme.paper };
}
