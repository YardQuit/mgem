// SPDX-License-Identifier: GPL-3.0-or-later
// Reads from what Hyprland tells which widths the windows of a strip have on the screen.
.pragma library
.import Mgem.Settings as Settings

/**
 * Returns the widths of what is seen of the strip on a workspace, by its name, in the form that a layout has them, or
 * null when no window stands there. `text` is a JSON list of what "hyprctl -j monitors" and "hyprctl -j clients"
 * print. A window that is cut at the edge of the screen counts with the part that is seen.
 */
function onScreen(text, workspace) {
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
    const widthAt = {};
    for (const one of there)
        widthAt[one.at[0]] = one.size[0];
    const columns = Object.keys(widthAt).map(left => ({ left: Number(left), right: Number(left) + widthAt[left] }))
        .sort((one, other) => one.left - other.left);
    // Half of the gap between two windows belongs to each.
    const half = columns.length > 1 ? (columns[1].left - columns[0].right) / 2 : 0;
    const seen = columns.map(one => Math.min(to, one.right + half) - Math.max(from, one.left - half))
        .filter(part => part >= (to - from) * Settings.StripLayouts.least / 100);
    return Settings.StripLayouts.checked(seen);
}
