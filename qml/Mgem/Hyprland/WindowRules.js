// SPDX-License-Identifier: GPL-3.0-or-later
// The list of the open windows: their order, and how each is named.
.pragma library
.import Mgem.Files as Files

// The workspace of the hidden windows, which hyprland/hiding.lua gives them.
const HIDDEN = "special:mgem-hidden";

/** Whether this is the address of a window, in the form that Hyprland's events have. */
function isAddress(text) {
    return /^[0-9a-f]{1,16}$/.test(text);
}

/**
 * Returns what is shown of a window in place of its `title`, which can have anything in it. One without a title has the
 * name of its `program`, and without that too the result is empty.
 */
function nameOf(title, program) {
    const found = [title, program].find(text => (text ?? "").trim() !== "") ?? "";
    // No line is wide enough for more, and measuring a long one takes time.
    return Files.Listing.shown(found.trim().slice(0, 300));
}

/**
 * Returns `windows`, each with an `address`, in the order of the addresses in the text `order`. Those that are not in
 * it come last.
 */
function ordered(windows, order) {
    const places = new Map(order.split(" ").map((address, place) => [address, place]));
    const place = one => places.get(one.address) ?? places.size;
    // Qt's engine may change the order of equal ones.
    return windows.map((one, at) => ({ one: one, at: at }))
        .sort((a, b) => place(a.one) - place(b.one) || a.at - b.at).map(found => found.one);
}

/**
 * Returns `windows`, each with the `workspace` that it is on, by workspace: a list with the `workspace` and its
 * `windows`, which keep their order. The numbered workspaces come first, by their number, then others by their name,
 * and the hidden windows last.
 */
function byWorkspace(windows) {
    const found = [];
    for (const one of windows) {
        const group = found.find(other => other.workspace === one.workspace);
        if (group)
            group.windows.push(one);
        else
            found.push({ workspace: one.workspace, windows: [one] });
    }
    const number = group => /^\d+$/.test(group.workspace) ? Number(group.workspace)
        : group.workspace === HIDDEN ? Number.MAX_VALUE : Number.MAX_SAFE_INTEGER;
    return found.sort((a, b) => number(a) - number(b) || (a.workspace < b.workspace ? -1 : 1));
}
