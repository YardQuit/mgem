// SPDX-License-Identifier: GPL-3.0-or-later
// Reads from what Hyprland tells which widths the windows of a strip have on the screen.
.pragma library
.import Mgem.Settings as Settings

/**
 * Returns what is seen of the strip on a workspace, by its name: the `widths`, in the form that a layout has them, and
 * the `classes` of the windows there, or null when no window stands there. `text` is a JSON list of what
 * "hyprctl -j monitors" and "hyprctl -j clients" print. A window that is cut at the edge of the screen counts with the
 * part that is seen. The window of the process `asking`, if it has one in the strip, is left out: the others count as
 * they would stand without it.
 */
function seen(text, workspace, asking) {
    let told = [];
    try {
        told = JSON.parse(text);
    } catch (error) {
        return null;
    }
    const [monitors, clients] = told, there = clients.filter(one => one.workspace.name === workspace && !one.floating);
    const monitor = monitors.find(one => one.id === there[0]?.monitor);
    if (!monitor)
        return null;
    const wide = (monitor.transform % 2 === 1 ? monitor.height : monitor.width) / monitor.scale;
    const from = monitor.x + monitor.reserved[0], to = monitor.x + wide - monitor.reserved[2];
    // The windows of a stack are all in one place, and so are the left and right of those above each other.
    const widthAt = {}, classAt = {}, others = new Set();
    for (const one of there) {
        widthAt[one.at[0]] = one.size[0];
        if (one.pid === asking)
            continue;
        others.add(one.at[0]);
        // Of a stack the one in front is meant.
        if (!(one.at[0] in classAt) || one.visible)
            classAt[one.at[0]] = one.class ?? "";
    }
    const columns = Object.keys(widthAt).map(left => ({ left: Number(left), right: Number(left) + widthAt[left] }))
        .sort((one, other) => one.left - other.left);
    // Half of the gap between two windows belongs to each.
    const half = columns.length > 1 ? (columns[1].left - columns[0].right) / 2 : 0;
    // Those to the right of the one left out move up to it, and all of them back to the edge where that leaves room.
    const rest = [];
    let moved = 0;
    for (const { left, right } of columns) {
        if (others.has(left))
            rest.push({ left: left - half - moved, right: right + half - moved, class: classAt[left] });
        else
            moved = right - left + 2 * half;
    }
    const room = moved > 0 && rest.length > 0 ? Math.max(0, Math.min(to - rest[rest.length - 1].right, from - rest[0].left)) : 0;
    const parts = rest
        .map(one => ({ width: Math.min(to, one.right + room) - Math.max(from, one.left + room), class: one.class }))
        .filter(part => part.width >= (to - from) * Settings.StripLayouts.least / 100);
    const widths = Settings.StripLayouts.checked(parts.map(part => part.width));
    return widths && { widths: widths, classes: parts.map(part => part.class) };
}
