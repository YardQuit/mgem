// SPDX-License-Identifier: GPL-3.0-or-later
// Which of Ladybird's own colour themes goes with a theme of MGEM's. Colours are "#rrggbb".
.pragma library
.import "../Toolkit/Palette.js" as Palette

// Ladybird's themes, each with the colour it is made from. "neutral" is grey and is not among them.
const made = {
    harbor: "#2f6fd6", glacier: "#1798b8", lagoon: "#12957f", moss: "#3b8f3e", saffron: "#c99500",
    copper: "#d0631c", cherry: "#d1344b", blossom: "#d2459a", lavender: "#7563d4"
};
// A colour weaker than this, as OKLCH counts it, looks grey. MGEM's grounds that are meant to have a colour, navy and
// brown, are above it, and its greys and the near grey of Night are below.
const weakest = 0.014;

/**
 * Returns the name of Ladybird's theme that is nearest in hue to a theme of MGEM's. `colours` are those of its dark
 * mode: Ladybird has one theme for light and dark, and its bars take a colour best where the paper is dark. The paper
 * decides, or the accent when the paper is nearly grey, and "neutral" is for when both are.
 */
function theme(colours) {
    for (const colour of [colours.paper, colours.accent]) {
        const [, strength, hue] = Palette.lch(colour);
        if (strength >= weakest) {
            const away = name => Math.abs((Palette.lch(made[name])[2] - hue + 540) % 360 - 180);
            return Object.keys(made).reduce((best, name) => away(name) < away(best) ? name : best);
        }
    }
    return "neutral";
}
