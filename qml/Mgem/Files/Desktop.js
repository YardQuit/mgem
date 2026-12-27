// SPDX-License-Identifier: GPL-3.0-or-later
// Which icons stand on the desktop, and where.
.pragma library

/** The URI that stands for the window with the programs. */
const programs = "programs:";

// Returns an item of the kind Listing.parse returns, for a place.
function place(uri, name, icon) {
    return { uri, name, icon, folder: true, type: "inode/directory", link: false, readable: true, executable: true,
        size: 0, modified: 0, emblem: "" };
}

/**
 * Returns the desktop's items from the top down, column by column: the system,
 * the home folder and the programs, then `drives` and `files`, and the trash at the foot of the first column.
 * `rows` is how many fit in a column. A gap is null.
 */
function arrange(places, drives, files, trashFull, rows) {
    const items = [place(places.system, "System", "drive-harddisk"), place(places.home, "Home", "user-home"),
        Object.assign(place(programs, "Programs", "applications-other"), { folder: false }), ...drives, ...files];
    const foot = Math.max(rows - 1, 3);
    while (items.length < foot)
        items.push(null);
    items.splice(foot, 0, place(places.trash, "Trash", trashFull ? "user-trash-full" : "user-trash"));
    return items;
}
