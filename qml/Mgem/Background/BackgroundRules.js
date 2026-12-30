// SPDX-License-Identifier: GPL-3.0-or-later
// What is made of what background programs say of themselves. All of it comes from outside, by background.py.
.pragma library
.import "../Files/Listing.js" as Listing

// In JavaScript's letters, of which some signs take two. background.py has cut them already.
const longestKey = 100, longestName = 41, longestText = 130, mostSeen = 64;
/** How many programs are shown in the bar at most, and how many are looked at at all. */
const mostInBar = 4, mostPrograms = 32;
const mostLines = 500;
/** How many .desktop files are remembered. */
const mostKnown = 100;
// Programs that run others, by the name of the file without its version.
const interpreters = new Set(["bash", "dash", "electron", "gjs", "gjs-console", "java", "lua", "mono", "node", "perl",
    "php", "python", "qml", "quickshell", "ruby", "sh", "tclsh", "wish"]);
// The name of an icon in the icon theme, and one of a picture in the folder for these: neither is a path.
const iconName = /^[A-Za-z0-9][A-Za-z0-9._+@ -]{0,199}$/, pictureName = /^[0-9a-f]{64}-\d{1,6}x\d{1,6}\.png$/;

/** Returns a text as it is shown: on one line, with at most `most` letters. Anything else is an empty one. */
function text(given, most = longestText) {
    const start = typeof given === "string" ? given.slice(0, 4 * most).trim() : "", shown = Listing.shown(start);
    return shown.length > most ? shown.slice(0, most - 1).replace(/[\ud800-\udbff]$/, "") + "\u2026" : shown;
}

/** Returns what a line from background.py says, as an object. */
function told(line) {
    try {
        return Object(JSON.parse(line));
    } catch (error) {
        return {};
    }
}

/**
 * Returns the programs that background.py tells of, each with its `number`, `key`, `name`, `program`, `id`, `icon`,
 * the name of its picture when that is from the icon theme, `picture`, the name of a file, and whether it is
 * `passive`, wants `attention`, has a `menu` and has `only` that. The bar relies on nothing else that comes from there.
 */
function programs(given) {
    return list(given, mostPrograms).filter(one => Number.isInteger(one?.number)).map(one => ({
        number: one.number, key: text(one.key, longestKey), name: text(one.name, longestName),
        program: text(one.program, longestKey), id: text(one.id, longestKey),
        icon: iconName.test(one.icon) ? one.icon : "", picture: pictureName.test(one.picture) ? one.picture : "",
        passive: one.passive === true, attention: one.attention === true, menu: one.menu === true, only: one.only === true
    }));
}

/**
 * Returns a menu that background.py tells of: the `number` of the program, the `line` it belongs to, and the `lines`
 * in it, or null when the program does not answer. One has `divides`, or its `id` and `text`, and whether it is `off`,
 * `ticked` or has `more` below it.
 */
function menu(given) {
    return { number: given.number, line: given.line, lines: given.lines === null ? null
        : list(given.lines, mostLines).map(one => one?.divides === true ? { divides: true } : { id: one?.id,
            text: text(one?.text), off: one?.off === true, ticked: one?.ticked === true, more: one?.more === true }) };
}

function list(given, most) {
    return Array.isArray(given) ? given.slice(0, most) : [];
}

/**
 * Returns the name of our own drawing in one colour for the program that runs, or "". `drawings` is the toolkit's
 * Drawings, which also knows other names of a program. What a program says of itself, such as its id, is no reason
 * for one: it could be the name of another.
 */
function drawingFor(program, drawings) {
    const names = [drawings.aliases.get(program) ?? program, program.toLowerCase()];
    return names.map(name => name + "-symbolic").find(drawings.has) ?? "";
}

/**
 * Tells whether a program only runs others, so that it does not say which one it is. The id is then the best there is
 * to look for a .desktop file by.
 */
function runsOthers(program) {
    return interpreters.has(program);
}

/**
 * Tells whether an `icon` from the icon theme is one that MGEM draws itself, such as the loudspeaker: a program could
 * not be told from that part of the menu bar.
 */
function isOurs(icon, drawings) {
    return drawings.has(icon.replace(/-symbolic$/, ""));
}

/** Returns what the map `known` has for a `name`, or puts there what `find` returns. A map that is full begins anew. */
function remembered(known, name, find) {
    if (!known.has(name)) {
        if (known.size >= mostKnown)
            known.clear();
        known.set(name, find() ?? null);
    }
    return known.get(name);
}

/**
 * Returns the programs that are `shown` in the bar and the `rest`, behind an arrow, where there is room for `room`
 * icons, the arrow among them. No program has a second icon in the bar while another one has none there. One that is
 * hidden is in neither, and one that says it is not of interest now is not in the bar.
 */
function split(programs, room) {
    const seen = programs.filter(program => program.place !== "hidden");
    const wanted = seen.filter(program => program.place === "bar" && !program.passive);
    const first = inTurn(wanted).slice(0, mostInBar);
    const arrow = first.length < seen.length || first.length > room ? 1 : 0;
    const chosen = first.slice(0, Math.max(0, room - arrow));
    const shown = wanted.filter(program => chosen.includes(program));
    return { shown: shown, rest: seen.filter(program => !shown.includes(program)) };
}

// Returns the first icon of each program, then the second of each, and so on.
function inTurn(programs) {
    const counts = new Map();
    const turns = programs.map((program, place) => {
        const who = runsOthers(program.program) ? program.key : program.program;
        counts.set(who, (counts.get(who) ?? 0) + 1);
        return { program: program, turn: counts.get(who), place: place };
    });
    // Qt's sort does not keep the order of equal ones.
    return turns.sort((one, other) => one.turn - other.turn || one.place - other.place).map(one => one.program);
}

/**
 * Returns the `lines` of a long menu that are seen at once, `most` of them, from `start` on, and the place where the
 * `next` ones begin, or 0 when there are none. A line between choices is left out where it divides nothing.
 */
function page(entries, start, most) {
    const divides = entry => entry.divides === true;
    const left = entries.slice(start, start + most), next = start + most < entries.length ? start + most : 0;
    const needless = (entry, place) => divides(entry)
        && (place === 0 || place === left.length - 1 || divides(left[place + 1]));
    return { lines: left.filter((entry, place) => !needless(entry, place)), next: next };
}

/**
 * Returns the programs in the text of the file of those that were seen, each with its `key` and `name`. One that was
 * written down before it was known which program it is, by its id alone, is left out when it is there with both.
 */
function seen(given) {
    let found = [];
    try {
        found = JSON.parse(given);
    } catch (error) {
        return [];
    }
    const programs = (Array.isArray(found) ? found : []).slice(-mostSeen)
        .map(one => ({ key: text(one?.key, longestKey), name: text(one?.name, longestName) }));
    return programs.filter((one, place) => one.key !== ""
        && programs.findIndex(other => other.key === one.key) === place
        && !programs.some(other => other.name === one.name && other.key.endsWith(" " + one.key)));
}

/** Returns the text of that file with `programs`, which run now, at the end. The oldest of the others leave it. */
function withSeen(given, programs) {
    const before = seen(given), known = new Map(before.map(one => [one.key, one]));
    for (const { key, name } of programs) {
        known.delete(key);
        known.set(key, { key: key, name: name });
    }
    return JSON.stringify(Array.from(known.values()).slice(-mostSeen), null, 4) + "\n";
}

/**
 * Returns how a picture is shown in one colour. `data` has red, green, blue and opacity of each point, from 0
 * to 255, `width` in a row. The answer has `cut`, whether a figure is cut out of its ground, with the colours of
 * both, `ground` and `figure`. It is null for a picture that would be only a spot, such as a disc of one
 * colour, or that has nothing in it.
 */
function inked(data, width) {
    const found = solidPoints(data, width);
    if (found.points.length < 0.02 * data.length / 4 || isMissing(data, found.points))
        return null;
    const groups = twoColours(data, found.points, found.edge);
    if (groups.apart > 0.25 && groups.share > 0.03 && groups.share < 0.97 && groups.between < 0.13)
        return { cut: true, ground: groups.ground, figure: groups.figure };
    return found.points.length > 0.74 * found.box ? null : { cut: false, ground: groups.ground, figure: groups.figure };
}

// Returns the places in `data` of the `points` that cannot be seen through, those of them at the `edge`, and how many
// points the `box` around them has.
function solidPoints(data, width) {
    const height = data.length / 4 / width, points = [], edge = [];
    const solid = (x, y) => x >= 0 && y >= 0 && x < width && y < height && data[(y * width + x) * 4 + 3] > 127;
    let left = width, right = -1, top = height, bottom = -1;
    for (let y = 0; y < height; y++) {
        for (let x = 0; x < width; x++) {
            if (!solid(x, y))
                continue;
            const place = (y * width + x) * 4;
            points.push(place);
            if (!solid(x - 1, y) || !solid(x + 1, y) || !solid(x, y - 1) || !solid(x, y + 1))
                edge.push(place);
            left = Math.min(left, x);
            right = Math.max(right, x);
            top = Math.min(top, y);
            bottom = y;
        }
    }
    return { points: points, edge: edge, box: Math.max(0, right - left + 1) * Math.max(0, bottom - top + 1) };
}

// Parts the colours of the points into two groups: one like the edge, the `ground`, and the other like what is
// farthest from it, the `figure`. Returns them with how far they are `apart`, the `share` of the points that are
// in the figure, and the share that is `between` the two. That is large where one colour runs into the other.
function twoColours(data, points, edge) {
    const far = (place, colour) => Math.hypot(data[place] / 255 - colour[0], data[place + 1] / 255 - colour[1],
        data[place + 2] / 255 - colour[2]);
    const mean = places => {
        const sum = [0, 0, 0];
        for (const place of places)
            for (let part = 0; part < 3; part++)
                sum[part] += data[place + part];
        return sum.map(one => one / 255 / places.length);
    };
    let ground = mean(edge), farthest = edge[0], inside = [];
    for (const place of points)
        if (far(place, ground) > far(farthest, ground))
            farthest = place;
    let figure = mean([farthest]);
    for (let round = 0; round < 4; round++) {
        const outside = [];
        inside = [];
        for (const place of points)
            (far(place, figure) < far(place, ground) ? inside : outside).push(place);
        if (inside.length === 0 || outside.length === 0)
            break;
        ground = mean(outside);
        figure = mean(inside);
    }
    const apart = Math.hypot(...ground.map((part, place) => part - figure[place]));
    const between = points.filter(place => Math.abs(far(place, ground) - far(place, figure)) < 0.5 * apart);
    return { ground: ground, figure: figure, apart: apart, share: inside.length / points.length,
        between: between.length / points.length };
}

// Quickshell has black and purple squares for a picture that it cannot load, and does not say so otherwise.
function isMissing(data, points) {
    return points.every(place => data[place + 1] < 3 && Math.abs(data[place] - data[place + 2]) < 3)
        && points.some(place => data[place] > 200);
}
