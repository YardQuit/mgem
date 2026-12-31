// SPDX-License-Identifier: GPL-3.0-or-later
// Where the parts of the menu bar stand, and what gives way where there is too little room.
.pragma library

// From the edges of the screen, and between the menus, the zones and the icons of programs and what is beside them.
const margin = 6;
const apart = 8;
// What the icons of programs leave free besides.
const spare = 16;
// The narrowest that a menu name is ever made.
const narrowest = 24;

// The parts that leave the bar where even so there is too little room, the first of them first. The clock leaves only
// when the menu names cannot be cut short any more, and is not here.
const givingWay = ["applet:", "awake", "layout", "vpn", "notices", "volume", "windows", "workspaces", "background",
    "doing", "battery"];

function between(one, other) {
    if (one.startsWith("applet:") && other.startsWith("applet:"))
        return 0;
    return one === "background" || other === "background" ? apart : 2;
}

// Those of the parts that take room, each with its name and width.
function standing(parts) {
    return parts.filter(part => part.width > 0);
}

function widthOf(parts) {
    const found = standing(parts);
    return found.reduce((sum, part, place) => sum + part.width
        + (place > 0 ? between(found[place - 1].name, part.name) : 0), 0);
}

// The room that menus of this width and these zones take together.
function needed(menus, zones) {
    return ["left", "centre", "right"].map(zone => widthOf(zones[zone]))
        .reduce((sum, width) => sum + (width > 0 ? apart + width : 0), 2 * margin + menus);
}

// The widest that menu names can be so that all are at most `room` wide together, the narrower ones left whole.
function cap(widths, room) {
    const sorted = widths.slice().sort((one, other) => one - other);
    for (let place = 0; place < sorted.length; place++) {
        const share = room / (sorted.length - place);
        if (sorted[place] > share)
            return share;
        room -= sorted[place];
    }
    return Infinity;
}

/**
 * Returns what there is room for in a bar `width` wide. `menus` are the widths of the menu names, the first of which
 * is never cut short; where the others would have to be cut below `least`, the clock goes. `zones` has for `left`,
 * `centre` and `right` the parts in order, each with its `name` and `width`; "background" has the width of its arrow
 * alone. `cell` is the room of one icon of a program. The result has the `dropped` parts by name, the `limit` of a
 * menu name, or 0 for none, and how many `icons` of programs there is room for.
 */
function fit(width, menus, least, zones, cell) {
    const left = Object.assign({}, zones), dropped = {};
    const whole = menus.reduce((sum, one) => sum + one, 2 * Math.max(0, menus.length - 1));
    const drop = part => {
        dropped[part.name] = true;
        for (const zone of ["left", "centre", "right"])
            left[zone] = left[zone].filter(other => other !== part);
    };
    for (const kind of givingWay) {
        const found = standing([].concat(left.left, left.centre, left.right))
            .filter(part => kind === "applet:" ? part.name.startsWith(kind) : part.name === kind);
        // The last applet first.
        for (const part of found.reverse())
            if (needed(whole, left) > width)
                drop(part);
    }
    let limit = 0;
    const names = menus.slice(1);
    const rest = () => width - needed(whole, left) + names.reduce((sum, one) => sum + one, 0);
    if (needed(whole, left) > width && names.length > 0) {
        const clock = [].concat(left.left, left.centre, left.right).find(part => part.name === "clock");
        if (clock && names.reduce((sum, one) => sum + Math.min(one, least), 0) > rest())
            drop(clock);
        limit = Math.floor(Math.max(narrowest, cap(names, rest())));
    }
    const others = {};
    for (const zone of ["left", "centre", "right"])
        others[zone] = left[zone].filter(part => part.name !== "background");
    const free = width - needed(whole, others) - spare;
    return { dropped: dropped, limit: limit, icons: Math.max(0, Math.floor(free / (cell + 2))) };
}

/**
 * Returns the `x` of each part by name. `menus` is how wide the menu names are together, `zones` as for `fit` but with
 * what was dropped left out and each with its real width, and `snap` puts a length on a pixel of the screen.
 */
function places(width, menus, zones, snap) {
    const found = {};
    const lay = (parts, x) => {
        parts.forEach((part, place) => {
            found[part.name] = x;
            const next = parts[place + 1];
            x += part.width + (next ? between(part.name, next.name) : 0);
        });
        return x;
    };
    const left = standing(zones.left), centre = standing(zones.centre);
    let right = standing(zones.right);
    const leftEnd = lay(left, margin + menus + (left.length > 0 ? apart : 0));
    // Icons of programs that lead the right zone come and go, and the rest keeps its pixels.
    const icons = right[0]?.name === "background" ? right[0] : null;
    if (icons)
        right = right.slice(1);
    let rightStart = snap(width - margin - widthOf(right));
    lay(right, rightStart);
    if (icons) {
        rightStart = snap(rightStart - icons.width - (right.length > 0 ? apart : 0));
        found[icons.name] = rightStart;
    }
    // The centre is in the middle of the screen, and moves aside for what is at either side.
    const wide = widthOf(centre), end = icons || right.length > 0 ? rightStart - apart : width - margin;
    lay(centre, snap(Math.max(leftEnd + apart, Math.min((width - wide) / 2, end - wide))));
    return found;
}
