// SPDX-License-Identifier: GPL-3.0-or-later
// Where the parts of the menu bar stand, and what gives way where there is too little room.
.pragma library

// The room between what is seen of two neighbours. Each part has half of it at each side of what it draws and stands
// against the next one, so that one can be clicked up to the other. The same is left at the edges of the screen.
const room = 16;
const margin = room / 2;
// What the icons of programs leave free besides.
const spare = 16;
// The narrowest that a menu name is ever made.
const narrowest = 24;

// The parts that leave the bar where even so there is too little room, the first of them first. The clock leaves only
// when the menu names cannot be cut short any more, and is not here. A recording and what is shared never leave: nobody
// is to be seen by others without knowing it.
const givingWay = ["applet:", "awake", "layout", "vpn", "notices", "volume", "bluetooth", "network", "windows",
    "workspaces", "background", "doing", "battery"];

// Returns the parts of a zone with the gaps that take no room now set to no width. A gap is empty room that the
// person has put in. All of them count while nothing between two shown parts is missing. Where something that stands
// among them is not shown, only the longest run of them counts, so that the room does not add up; at an end of the
// zone, only the run that stands at that end.
function spaced(parts) {
    const found = parts.slice();
    let start = 0;
    for (let end = 0; end <= found.length; end++) {
        const part = found[end];
        if (part && (part.gap || part.width <= 0))
            continue;
        const runs = [];
        let missing = false;
        for (let place = start; place < end; place++) {
            if (!found[place].gap)
                missing = true;
            else if (place > start && found[place - 1].gap)
                runs[runs.length - 1].push(place);
            else
                runs.push([place]);
        }
        const gaps = [].concat(...runs);
        const kept = !missing ? gaps
            : start > 0 && end < found.length ? runs.reduce((most, run) => run.length > most.length ? run : most, [])
            : start > 0 ? runs.find(run => run.includes(end - 1)) ?? []
            : end < found.length ? runs.find(run => run.includes(start)) ?? [] : [];
        for (const place of gaps)
            if (!kept.includes(place))
                found[place] = Object.assign({}, found[place], { width: 0 });
        start = end + 1;
    }
    return found;
}

// Those of the parts that take room.
function standing(parts) {
    return spaced(parts).filter(part => part.width > 0);
}

function widthOf(parts) {
    return standing(parts).reduce((sum, part) => sum + part.width, 0);
}

// The room that menus of this width and these zones take together.
function needed(menus, zones) {
    return ["left", "centre", "right"].map(zone => widthOf(zones[zone]))
        .reduce((sum, width) => sum + width, 2 * margin + menus);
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
 * `centre` and `right` the parts in order, each with its `name` and `width`, 0 for one that is not shown, and `gap`
 * for a gap; "background" has the width of its arrow alone. `cell` is the room of one icon of a program. The result
 * has the `dropped` parts by name, the `limit` of a menu name, or 0 for none, and how many `icons` of programs there is
 * room for.
 */
function fit(width, menus, least, zones, cell) {
    const left = Object.assign({}, zones), dropped = {};
    const whole = menus.reduce((sum, one) => sum + one, 0);
    const all = () => [].concat(left.left, left.centre, left.right);
    const drop = part => {
        dropped[part.name] = true;
        for (const zone of ["left", "centre", "right"])
            left[zone] = left[zone].map(one => one.name === part.name ? Object.assign({}, one, { width: 0 }) : one);
    };
    // Those for which `wanted` holds, the last first, for as long as there is too little room.
    const give = wanted => {
        for (const part of all().filter(part => part.width > 0 && wanted(part)).reverse())
            if (needed(whole, left) > width)
                drop(part);
    };
    give(part => part.gap);
    for (const kind of givingWay)
        give(part => kind === "applet:" ? part.name.startsWith(kind) : part.name === kind);
    let limit = 0;
    const names = menus.slice(1);
    const rest = () => width - needed(whole, left) + names.reduce((sum, one) => sum + one, 0);
    if (needed(whole, left) > width && names.length > 0) {
        const clock = all().find(part => part.name === "clock" && part.width > 0);
        if (clock && names.reduce((sum, one) => sum + Math.min(one, least), 0) > rest())
            drop(clock);
        limit = Math.floor(Math.max(narrowest, cap(names, rest())));
    }
    const arrow = all().find(part => part.name === "background")?.width ?? 0;
    const free = width - needed(whole, left) + arrow - spare;
    return { dropped: dropped, limit: limit, icons: Math.max(0, Math.floor(free / cell)) };
}

/**
 * Returns the `x` of each part by name. `menus` is how wide the menu names are together, `zones` as for `fit` but with
 * no width for what was dropped and the real width of the others, and `snap` puts a length on a pixel of the screen.
 */
function places(width, menus, zones, snap) {
    const found = {};
    const lay = (parts, x) => {
        for (const part of parts) {
            found[part.name] = x;
            x += part.width;
        }
        return x;
    };
    const edge = snap(margin);
    const leftEnd = lay(standing(zones.left), edge + menus);
    let right = standing(zones.right);
    // Icons of programs that lead the right zone come and go, and the rest keeps its pixels.
    const icons = right[0]?.name === "background" ? right[0] : null;
    if (icons)
        right = right.slice(1);
    let rightStart = snap(width - edge - right.reduce((sum, part) => sum + part.width, 0));
    lay(right, rightStart);
    if (icons) {
        rightStart = snap(rightStart - icons.width);
        found[icons.name] = rightStart;
    }
    // The centre is in the middle of the screen, and moves aside for what is at either side.
    const centre = standing(zones.centre), wide = centre.reduce((sum, part) => sum + part.width, 0);
    lay(centre, snap(Math.max(leftEnd, Math.min((width - wide) / 2, rightStart - wide))));
    return found;
}

/**
 * Returns the item that is all an applet draws, where that can be told without guessing, or null: the one child that is
 * narrower than the applet and centred in it by its anchors. The applet has an implicit width and paints nothing
 * itself. A child that fills it, such as a mouse area, does not count.
 */
function drawing(applet) {
    if (applet.implicitWidth <= 0 || applet.color !== undefined && applet.color.a > 0)
        return null;
    const found = Array.from(applet.children).filter(child => child.width > 0 && child.width < applet.width - 0.5);
    return found.length === 1 && found[0].anchors.centerIn === applet ? found[0] : null;
}

/**
 * Returns what is shared, as Sharing.qml has it, from a line of JSON, or null when it is no such list.
 */
function shared(line) {
    try {
        const list = JSON.parse(line);
        const fine = one => Number.isInteger(one?.number) && one.number > 0 && Number.isFinite(one.since)
            && typeof one.who === "string" && typeof one.what === "string";
        return Array.isArray(list) && list.every(fine) ? list : null;
    } catch (error) {
        return null;
    }
}

/**
 * Returns all that is shared, the oldest first, when the connection `from` says that `list` is what it knows of. What
 * others have said stays. Each in the result has the connection as its `from`.
 */
function sharedWith(all, from, list) {
    return all.filter(one => one.from !== from).concat(list.map(one => Object.assign({}, one, { from: from })))
        .sort((one, other) => one.since - other.since || one.number - other.number);
}

// Returns the next menu after the one at `from`, around, whose name begins with `letter`, or -1.
function named(names, from, letter) {
    for (let step = 1; step <= names.length; step++) {
        const place = (from + step) % names.length;
        if (names[place].toLowerCase().startsWith(letter))
            return place;
    }
    return -1;
}
