// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

/**
 * Returns those of the `items`, in the form that PickList has them, in which all words of `text` are found:
 * in the name, the detail, or in `words`, which an item can have to be found by.
 */
function found(items, text) {
    const words = text.toLowerCase().split(/\s+/).filter(word => word !== "");
    return words.length === 0 ? items : items.filter(item => {
        const said = [item.name, item.detail, item.words].join("\n").toLowerCase();
        return words.every(word => said.includes(word));
    });
}

/** Returns `text` without case and accents, to compare what is typed with a name. */
function folded(text) {
    // Most names have none, and there can be many of them.
    return /^[\x00-\x7f]*$/.test(text) ? text.toLowerCase()
        : text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
}

/** Returns what an item is called with its detail: "Stockholm, Sweden". */
function called(item) {
    return [item.name, item.detail].filter(part => part).join(", ");
}

/** Returns what the item with this `value` is called, or the value itself when there is none. */
function nameOf(value, items) {
    const item = items.find(item => item.value === value);
    return item ? called(item) : value;
}
