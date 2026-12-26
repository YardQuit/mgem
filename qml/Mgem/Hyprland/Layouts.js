// SPDX-License-Identifier: GPL-3.0-or-later
// Reads which keyboard layout is in use from what Hyprland says about its keyboards.
.pragma library

/**
 * Returns the keyboard that counts: its \c name and the \c text for the layout in use,
 * such as "SE". Returns null when no keyboard has several layouts. Takes the answer to
 * "hyprctl devices -j" and the name of the keyboard that was switched last, or "". A
 * layout that is there twice, with other variants, has its number behind it: "US", "US2".
 */
function inUse(answer, last) {
    let keyboards;
    try {
        keyboards = JSON.parse(answer).keyboards;
    } catch (error) {
        return null;
    }
    if (!Array.isArray(keyboards))
        return null;
    const several = keyboards.filter(keyboard => typeof keyboard?.name === "string"
        && typeof keyboard.layout === "string" && keyboard.layout.includes(","));
    const keyboard = several.find(keyboard => keyboard.name === last) ?? several.find(keyboard => keyboard.main)
        ?? several[0];
    const names = keyboard?.layout.split(",") ?? [], index = keyboard?.active_layout_index;
    if (!names[index])
        return null;
    const before = names.slice(0, index).filter(name => name === names[index]).length;
    return { name: keyboard.name, text: names[index].toUpperCase() + (before > 0 ? before + 1 : "") };
}

/** Returns the keyboard's name in the data of Hyprland's event "activelayout". */
function keyboardOf(data) {
    return data.split(",")[0];
}
