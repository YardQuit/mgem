// SPDX-License-Identifier: GPL-3.0-or-later
// Finds programs by what is typed.
.pragma library

// How well a program fits a word, 0 for not at all.
function fit(item, word) {
    const name = item.name.toLowerCase();
    if (name.startsWith(word))
        return 4;
    if (name.split(/[^\p{L}\p{N}]+/u).some(part => part.startsWith(word)))
        return 3;
    if (name.includes(word))
        return 2;
    return [item.detail, item.words, item.value].join("\n").toLowerCase().includes(word) ? 1 : 0;
}

/**
 * Returns the programs in which all words of `text` are found, the best first. A name that begins
 * with a word is better than one that has it further on, and a name better than what is said about
 * the program. Those that fit equally well keep their order. Without a word all are returned.
 */
function ranked(items, text) {
    const words = text.toLowerCase().split(/\s+/).filter(word => word);
    return items.map((item, place) => ({ item, place, fits: words.map(word => fit(item, word)) }))
        .filter(found => found.fits.every(fit => fit > 0))
        .map(found => Object.assign(found, { sum: found.fits.reduce((sum, fit) => sum + fit, 0) }))
        // Qt's sort does not keep the order of equals.
        .sort((one, other) => other.sum - one.sum || one.place - other.place)
        .map(found => found.item);
}
