// SPDX-License-Identifier: GPL-3.0-or-later
// The names that a person gives to things that are kept in a list, such as layouts and collections, each with its
// \c name.
.pragma library
.import Mgem.Files as Files

// How long such a name is at most.
const longest = 60;

/** Whether there is something to see in a name. One without is as good as none. */
function seen(text) {
    // What Listing.shown marks, joiners and marks that choose a form take no room or look like a space.
    return /[^\s\ufffd\u200c\u200d\ufe00-\ufe0f]/.test(Files.Listing.shown(text));
}

/** Returns a text cut to the longest, without half a sign at the end. */
function cut(text) {
    return text.slice(0, longest).replace(/[\ud800-\udbff]$/, "");
}

/** Returns the one in a list that has a name, or null. */
function named(list, name) {
    return list.find(one => one.name === name) ?? null;
}

/** Returns a name that none in a list has: `base`, without a number that it ends in, and the first free one from `from`. */
function freeName(list, base, from) {
    const start = cut(base.replace(/ \d+$/, "")).slice(0, longest - 10).replace(/[\ud800-\udbff]$/, "").trim();
    let number = from;
    while (named(list, `${start} ${number}`))
        number += 1;
    return `${start} ${number}`;
}
