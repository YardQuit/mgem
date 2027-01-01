// SPDX-License-Identifier: GPL-3.0-or-later
// Reads from what Hyprland tells how the windows of a strip stand on the screen.
.pragma library
.import Mgem.Settings as Settings

/**
 * Returns what is seen of the strip on a workspace, by its name: the `layout` of its windows, without a name, and the
 * `classes` of these, in the order of the windows of a layout, or null when no window stands there. A stack is one in
 * the layout, without programs, and has its classes as StripLayouts has the programs of one. `text` is a JSON
 * list of what "hyprctl -j monitors" and "hyprctl -j clients" print. A window that is cut at the edge of the screen
 * counts with the part that is seen. The window of the process `asking`, if it has one in the strip, is left out: the
 * others count as they would stand without it.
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
    const others = there.filter(one => one.pid !== asking);
    // The windows of a stack are all in one place, and those above each other have the same left and right.
    const widthAt = {}, rowsAt = {};
    for (const one of there) {
        const [left, top] = one.at;
        widthAt[left] = one.size[0];
        if (one.pid === asking)
            continue;
        const rows = rowsAt[left] ?? (rowsAt[left] = {});
        // Of a stack the one in front is meant.
        if (!(top in rows) || one.visible)
            rows[top] = one;
    }
    const columns = Object.keys(widthAt).map(left => ({ left: Number(left), right: Number(left) + widthAt[left] }))
        .sort((one, other) => one.left - other.left);
    // Half of the gap between two windows belongs to each.
    const half = columns.length > 1 ? (columns[1].left - columns[0].right) / 2 : 0;
    // Those to the right of the one left out move up to it, and all of them back to the edge where that leaves room.
    const rest = [];
    let moved = 0;
    for (const { left, right } of columns) {
        if (left in rowsAt)
            rest.push({ left: left - half - moved, right: right + half - moved, rows: rowsOf(rowsAt[left], others) });
        else
            moved = right - left + 2 * half;
    }
    const room = moved > 0 && rest.length > 0
        ? Math.max(0, Math.min(to - rest[rest.length - 1].right, from - rest[0].left)) : 0;
    const parts = rest
        .map(one => ({ width: Math.min(to, one.right + room) - Math.max(from, one.left + room), rows: one.rows }))
        .filter(part => part.width >= (to - from) * Settings.StripLayouts.least / 100);
    const widths = Settings.StripLayouts.checked(parts.map(part => part.width));
    if (!widths)
        return null;
    const layout = { widths: widths };
    if (parts.some(part => part.rows.length > 1))
        layout.below = Settings.StripLayouts.checkedBelow(parts.map(part => part.rows.slice(1)), layout);
    // More windows than a layout has room for are left out.
    const classes = Settings.StripLayouts.windowsOf(layout).map(one => parts[one.place].rows[one.row].class);
    const stacked = classes.some(one => one.programs);
    return { layout: !stacked ? layout
            : Settings.StripLayouts.filled(layout, classes.map(one => one.programs ? { programs: [], front: 0 } : "")),
        classes: classes };
}

// Returns the class of a window among all in the strip, or for a stack those of its windows.
function classOf(window, all) {
    const members = (window.grouped ?? []).map(address => all.find(one => one.address === address)).filter(one => one);
    // Of two the window that asks can have been one. Alone in a stack is who was so before.
    return members.length > 1 || window.grouped?.length === 1
        ? { programs: members.map(one => one.class ?? ""), front: members.indexOf(window) } : window.class ?? "";
}

// Returns the windows of a column, by where each begins, from top to bottom: the part of the height in percent that
// each has, and its class, as classOf has it among `all`.
function rowsOf(rows, all) {
    const list = Object.values(rows).sort((one, other) => one.at[1] - other.at[1]);
    // To each belongs what is between two, which is a gap and a title.
    const between = list.length > 1 ? list[1].at[1] - list[0].at[1] - list[0].size[1] : 0;
    const whole = list.reduce((all, one) => all + one.size[1] + between, 0);
    return list.map(one => ({ height: (one.size[1] + between) * 100 / whole, class: classOf(one, all) }));
}
