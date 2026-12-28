// SPDX-License-Identifier: GPL-3.0-or-later
// The regions that the system has, from what "locale -av" prints.
.pragma library

/**
 * Returns the regions as a list to choose from, by country, after one for the region of the system. Those in
 * another script than a country's usual one are left out, since Qt has no names for them.
 */
function known(text) {
    const found = text.split(/^locale: /m).map(part => {
        const field = name => new RegExp(`^ *${name} \\| *(.+)$`, "m").exec(part)?.[1] ?? "";
        const value = /^([a-z]{2,3}_[A-Z]{2})\.utf8\s/.exec(part)?.[1];
        return value && { name: field("territory") || value, value: value, detail: field("language"), words: value };
    }).filter(region => region);
    found.sort((a, b) => a.name.localeCompare(b.name) || a.detail.localeCompare(b.detail));
    return [{ name: qsTr("As the system"), value: "", detail: "" }].concat(found);
}

/** Returns what a region is called, "Sweden, Swedish", or its value when it is not one of the `known`. */
function nameOf(value, known) {
    const item = known.find(item => item.value === value);
    return item ? [item.name, item.detail].filter(part => part).join(", ") : value;
}
