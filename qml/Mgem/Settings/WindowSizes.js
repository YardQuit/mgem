// SPDX-License-Identifier: GPL-3.0-or-later
// The sizes in pixels that a window can be given: how one is written, those to choose from, and one's own.
.pragma library

/** The smallest and the largest number of pixels that can be asked for. */
const least = 100, largest = 8192;
/** How many sizes of one's own are kept. */
const most = 6;
/** The sizes that recordings usually have. */
const usual = ["1920x1080", "1280x720", "1080x1080", "1080x1920"];

/** Returns a number of pixels from what was typed, or null for what is no whole number within the limits. */
function pixels(text) {
    const number = /^\s*[0-9]{1,5}\s*$/.test(text) ? Number(text) : 0;
    return number >= least && number <= largest ? number : null;
}

/** Returns a size, a list of width and height, from a text such as "1920x1080", or null. */
function parsed(text) {
    const size = text.split("x").map(pixels);
    return size.length === 2 && !size.includes(null) ? size : null;
}

/** Whether this is a size in the one form that settings have it in. */
function isSize(text) {
    return parsed(text)?.join("x") === text;
}

/** Returns a size as it is shown to people. */
function spoken(size) {
    return `${size[0]} x ${size[1]}`;
}

/** Returns the sizes to choose from, those of one's own last. `values` are the settings. */
function all(values) {
    return usual.concat(values.windowSizes.map(one => one.name));
}

/** Returns the changes to the settings that keep a size and what was measured. The oldest size goes for one too many. */
function kept(values, size, framed) {
    const name = size.join("x"), others = values.windowSizes.filter(one => one.name !== name);
    return {
        windowSizes: usual.includes(name) ? values.windowSizes : others.concat({ name: name }).slice(-most),
        sizeFramed: framed
    };
}
