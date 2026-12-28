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
