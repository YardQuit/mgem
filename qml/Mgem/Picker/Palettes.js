// SPDX-License-Identifier: GPL-3.0-or-later
// The colours that are kept, in palettes: a list of { name, colours }, each colour { colour, name } with "#rrggbb" and a name
// or an empty text. The first palette is there always and has what was picked, the newest first.
.pragma library

/** How many palettes there can be, how many colours in each, and how many letters a name can have. */
const mostPalettes = 50, mostColours = 500, mostLetters = 60;

// Ends of lines, and signs that cannot be seen or turn the text after them around.
const unseen = /[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2066-\u2069\ufeff]+/g;

const isColour = text => typeof text === "string" && /^#[0-9a-f]{6}$/i.test(text);
const objects = list => (Array.isArray(list) ? list : []).filter(one => typeof one === "object" && one !== null);

/** Returns a name as it is kept: on one line, without what cannot be seen, and not too long. */
function tidy(name) {
    return typeof name !== "string" ? "" : Array.from(name.replace(unseen, " ").trim()).slice(0, mostLetters).join("");
}

/**
 * Returns the `palettes` in the text of the file, without what is wrong in it. It is `broken` when the text cannot be
 * read at all, so that it is not written over.
 */
function read(text) {
    let found = {};
    let broken = false;
    if (text.trim() !== "") {
        try {
            found = JSON.parse(text);
        } catch (error) {
            broken = true;
        }
    }
    const palettes = objects(found?.palettes).slice(0, mostPalettes).map(palette => ({
        name: tidy(palette.name),
        colours: objects(palette.colours).filter(one => isColour(one.colour)).slice(0, mostColours)
            .map(one => ({ colour: one.colour.toLowerCase(), name: tidy(one.name) }))
    }));
    return { palettes: palettes.length ? palettes : [{ name: "", colours: [] }], broken: broken };
}

/** Returns the text of the file. */
function written(palettes) {
    return JSON.stringify({ palettes: palettes }, null, 2) + "\n";
}

// Returns the palettes with one of them changed.
const changed = (palettes, at, change) => palettes.map((palette, i) =>
    i === at ? Object.assign({}, palette, change(palette)) : palette);

/** Returns the palettes with a colour at the beginning of one. One that is there already comes to the front with its name. */
function withColour(palettes, at, colour, name) {
    return changed(palettes, at, ({ colours }) => {
        const before = colours.find(one => one.colour === colour);
        return { colours: [{ colour: colour, name: tidy(name) || before?.name || "" }]
            .concat(colours.filter(one => one !== before)).slice(0, mostColours) };
    });
}

/** Returns the palettes without a colour of one. */
function withoutColour(palettes, at, colour) {
    return changed(palettes, at, ({ colours }) => ({ colours: colours.filter(one => one.colour !== colour) }));
}

/** Returns the palettes with another name for a colour of one. */
function withName(palettes, at, colour, name) {
    return changed(palettes, at, ({ colours }) => ({
        colours: colours.map(one => one.colour === colour ? { colour: colour, name: tidy(name) } : one)
    }));
}

/** Returns the palettes with a new one, which is the last. */
function withPalette(palettes, name, colours) {
    return palettes.length >= mostPalettes ? palettes : palettes.concat([{ name: tidy(name), colours: colours }]);
}

/** Returns the palettes with another name for one. */
function renamed(palettes, at, name) {
    return changed(palettes, at, () => ({ name: tidy(name) }));
}

/** Returns the palettes without one, but for the first, which is only emptied. */
function withoutPalette(palettes, at) {
    return at === 0 ? changed(palettes, 0, () => ({ colours: [] })) : palettes.filter((palette, i) => i !== at);
}

/** Returns colours as plain text, one to a line, as `write` writes each. */
function asText(colours, write) {
    return colours.map(one => [write(one.colour), one.name].filter(text => text).join("  ") + "\n").join("");
}

/** Returns colours as a palette of GIMP, which Inkscape and Krita read too. */
function asGimp(name, colours) {
    const row = one => [1, 3, 5].map(at => String(parseInt(one.colour.slice(at, at + 2), 16)).padStart(3)).join(" ")
        + "\t" + (one.name || one.colour);
    return ["GIMP Palette", "Name: " + name, "Columns: 0", "#"].concat(colours.map(row)).join("\n") + "\n";
}
