// SPDX-License-Identifier: GPL-3.0-or-later
// The saved layouts of Strip. A layout is a name and the `widths` of its places side by side, in whole percents of the
// screen that make 100 together. It has perhaps `programs`, the program for each place, and `below`, a list for each
// place of the windows under the first one there, each with its `height` in percent and perhaps its `program`. The
// first one has the rest of the height. What changes something returns it anew, a layout or the settings to save, and
// leaves what it was given.
//
// A window of a layout is known by its number from 0, counted from the top of the first place to the bottom of the
// last.
.pragma library
.import "Names.js" as Names
.import Mgem.Files as Files

/** The smallest width. Hyprland makes no column narrower. */
const least = 5;
/** How many windows a layout can have side by side. */
const places = 100 / least;
/** The smallest height of a window above or below another. */
const leastHeight = 15;
/** How many layouts can be saved. */
const most = 40;

// What the widths make together.
const whole = 100;
// The name of a .desktop file without its ending. It is only looked up, never a part of a command.
const programForm = /^[^\x00-\x1f\x7f/]{1,200}$/;
// One line, with no space at its ends. A name goes to "mgem layout", where a dash would begin an option.
const nameForm = /^[^\x00-\x1f\x7f\s-]([^\x00-\x1f\x7f]{0,58}[^\x00-\x1f\x7f\s])?$/;

function sum(numbers) {
    return numbers.reduce((all, one) => all + one, 0);
}

/** Returns percents in proportion to some `parts`, numbers above 0, none below the smallest width, or `least`. */
function shared(parts, least = 100 / places) {
    let wide = parts.map(() => true), exact = [];
    for (let narrow = true; narrow;) {
        const room = whole - least * wide.filter(one => !one).length;
        const all = sum(parts.filter((_, place) => wide[place]));
        exact = parts.map((part, place) => wide[place] ? part * room / all : least);
        const fitting = exact.map((width, place) => wide[place] && width >= least);
        narrow = fitting.some((one, place) => one !== wide[place]);
        wide = fitting;
    }
    // What rounding down leaves goes to those that lost the most by it.
    const widths = exact.map(Math.floor), lost = place => exact[place] - widths[place];
    const order = widths.map((_, place) => place).sort((one, other) => lost(other) - lost(one) || one - other);
    order.slice(0, whole - sum(widths)).forEach(place => widths[place] += 1);
    return widths;
}

/** Returns widths from what a file has, made to fill the screen, or null for what cannot be widths. */
function checked(given) {
    if (!Array.isArray(given) || given.length < 1 || given.length > places)
        return null;
    return given.every(one => typeof one === "number" && one >= 0.01 && one <= 1e6) ? shared(given) : null;
}

/**
 * Returns the programs of the places from what a file has, or null when it is no list. What cannot be a program is an
 * empty text, which stands for none.
 */
function checkedPrograms(given) {
    if (!Array.isArray(given))
        return null;
    return given.slice(0, places).map(one => typeof one === "string" && programForm.test(one) ? one : "");
}

/**
 * Returns the windows under the first one of each place from what a file has, or null when it is no list. What is no
 * window is left out, and so are those that are too many beside the widths of the layout. Heights that do not fit are
 * made to, by their proportions.
 */
function checkedBelow(given, layout) {
    if (!Array.isArray(given))
        return null;
    let free = places - layout.widths.length;
    return given.slice(0, places).map(place => {
        const rows = (Array.isArray(place) ? place : [])
            .filter(one => typeof one?.height === "number" && one.height >= 0.01 && one.height <= 1e6)
            .slice(0, Math.min(Math.floor(whole / leastHeight) - 1, free));
        free -= rows.length;
        const first = whole - sum(rows.map(one => one.height));
        const heights = shared([Math.max(first, 0.01)].concat(rows.map(one => one.height)), leastHeight);
        return rows.map((one, row) => lower(heights[row + 1], checkedPrograms([one.program])[0]));
    });
}

// Returns a window under another as it is saved.
function lower(height, program) {
    return program === "" ? { height: height } : { height: height, program: program };
}

// Returns the places of a layout, each a list of its windows from top to bottom with their height and program.
function placesOf(layout) {
    return layout.widths.map((_, place) => {
        const under = layout.below?.[place] ?? [];
        return [{ height: whole - sum(under.map(one => one.height)), program: layout.programs?.[place] ?? "" }]
            .concat(under.map(one => ({ height: one.height, program: one.program ?? "" })));
    });
}

/**
 * Returns the windows of a layout, each with its `place` and its `row` there, from 0, its `height` in percent, its
 * `program`, by the name of the .desktop file or an empty text for none, and its `name`: 2, or 2a and 2b where there
 * are several above each other.
 */
function windowsOf(layout) {
    return [].concat(...placesOf(layout).map((rows, place) => rows.map((one, row) => ({ place: place, row: row,
        height: one.height, program: one.program,
        name: String(place + 1) + (rows.length > 1 ? "abcdef"[row] : "") }))));
}

/** Returns the program of each window of a layout, or an empty text for none. */
function programsOf(layout) {
    return windowsOf(layout).map(one => one.program);
}

/** Whether a layout has a program to start. */
function starts(layout) {
    return programsOf(layout).some(one => one !== "");
}

/** Returns the `heights` of the windows in each `place` of a layout that has several, as a list. */
function heightsOf(layout) {
    return placesOf(layout).map((rows, place) => ({ place: place, heights: rows.map(one => one.height) }))
        .filter(one => one.heights.length > 1);
}

// Returns a layout as it is saved, with places as placesOf has them. One that never had programs, or windows under
// others, has no list of them. Another that had some, as `before` says, keeps an empty one, since what is only left out
// stays in the file.
function made(name, widths, all, before) {
    const layout = { name: name, widths: widths }, firsts = all.map(rows => rows[0].program);
    if (firsts.some(one => one !== "") || before.programs !== undefined)
        layout.programs = firsts.some(one => one !== "") ? firsts : [];
    const split = all.some(rows => rows.length > 1);
    if (split || before.below !== undefined)
        layout.below = split ? all.map(rows => rows.slice(1).map(one => lower(one.height, one.program))) : [];
    return layout;
}

// Returns the layout with other windows in one place, a list as placesOf has it.
function put(layout, place, rows) {
    return made(layout.name, layout.widths, placesOf(layout).map((old, at) => at === place ? rows : old), layout);
}

/** Returns as many equal widths as `count`, or nearly equal ones. */
function equal(count) {
    return shared(Array.from({ length: count }, () => 1));
}

/**
 * Returns the widths with the border after a place moved by some percents, which one side takes from the other. Neither
 * gets less than the smallest width or `least`.
 */
function dragged(widths, place, by, least = 100 / places) {
    const next = widths.slice();
    const step = Math.max(least - widths[place], Math.min(widths[place + 1] - least, Math.round(by)));
    next[place] += step;
    next[place + 1] -= step;
    return next;
}

/** Returns the largest width that a place can have beside the others, each with the smallest width or `least`. */
function largest(widths, least = 100 / places) {
    return whole - least * (widths.length - 1);
}

/**
 * Returns the widths with that of one place set. The next place gives or takes the difference, or for the last one
 * the place before it, and the ones beyond give when that has no more. None gets less than the smallest width, or
 * `least`.
 */
function resized(widths, place, width, least = 100 / places) {
    const next = widths.slice(), others = widths.map((_, other) => other);
    let wanted = Math.max(least, Math.min(largest(widths, least), Math.round(width))) - widths[place];
    if (widths.length === 1)
        return next;
    next[place] += wanted;
    for (const other of others.slice(place + 1).concat(others.slice(0, place).reverse())) {
        const given = Math.min(wanted, next[other] - least);
        next[other] -= given;
        wanted -= given;
    }
    return next;
}

/** Returns the widths with one place more at the right, for which the others give an equal share. */
function widened(widths) {
    return shared(widths.concat(whole / widths.length));
}

/** Returns the widths without the last place, which the others share. */
function narrowed(widths) {
    return shared(widths.slice(0, -1));
}

/** Whether a layout can have this name. One without anything to see is as good as none. */
function isName(text) {
    return nameForm.test(text) && Names.seen(text);
}

/** Returns the layout with a name, or null. */
function named(values, name) {
    return Names.named(values.stripLayouts, name);
}

/** Returns the layout that a workspace, by its name, uses, or null. */
function usedOn(values, workspace) {
    return named(values, values.stripUses.find(one => one.name === workspace)?.layout ?? "");
}

/** Returns the names of the workspaces that use a layout. */
function workspacesOf(values, name) {
    return values.stripUses.filter(one => one.layout === name).map(one => one.name);
}

/** Returns the settings with which a workspace uses a layout, by their names, or none with an empty one. */
function using(values, workspace, name) {
    const others = values.stripUses.filter(one => one.name !== workspace);
    return { stripUses: name === "" ? others : others.concat({ name: workspace, layout: name }) };
}

/** Returns the settings with one layout more, which has the places of `layout`. */
function added(values, name, layout) {
    return { stripLayouts: values.stripLayouts.concat(made(name, layout.widths, placesOf(layout), layout)) };
}

/** Returns the settings with the places of a `layout` under a name, in place of those it had or as one layout more. */
function stored(values, name, layout) {
    const before = named(values, name);
    if (!before)
        return added(values, name, layout);
    const next = made(name, layout.widths, placesOf(layout), Object.assign({}, before, layout));
    return { stripLayouts: values.stripLayouts.map(one => one === before ? next : one) };
}

/** Whether two layouts have the same places and windows. Their names do not count. */
function alike(one, other) {
    return JSON.stringify([one.widths, windowsOf(one)]) === JSON.stringify([other.widths, windowsOf(other)]);
}

/** Returns a layout with other widths. The places at the left keep their windows. */
function edited(layout, widths) {
    const all = placesOf(layout);
    return made(layout.name, widths, widths.map((_, place) => all[place] ?? [{ height: whole, program: "" }]), layout);
}

/** Returns a layout with another program for one window, or none with an empty text. */
function given(layout, window, program) {
    const { place, row } = windowsOf(layout)[window];
    return put(layout, place, placesOf(layout)[place].map((one, at) => at === row
        ? { height: one.height, program: program } : one));
}

/**
 * Returns a layout with a place, by its number from 0, so many places further `by`, together with its width and its
 * windows. With 0 the place goes, and the others share its width. The last one stays.
 */
function moved(layout, place, by) {
    const kept = layout.widths.map((_, at) => at).filter(at => at !== place), all = placesOf(layout);
    if (by !== 0 && place < layout.widths.length)
        kept.splice(Math.max(0, place + by), 0, place);
    return kept.length === 0 ? layout : made(layout.name, shared(kept.map(place => layout.widths[place])),
        kept.map(place => all[place]), layout);
}

/** Returns a layout with a program for each window, by their names, or empty texts for none. */
function filled(layout, programs) {
    return programs.reduce((next, program, window) => given(next, window, program), layout);
}

/** Returns the widths of a layout, and the heights in those places that have several windows: "40/25:60+40/35%". */
function described(layout) {
    return placesOf(layout).map((rows, place) => layout.widths[place]
        + (rows.length > 1 ? ":" + rows.map(one => one.height).join("+") : "")).join("/") + "%";
}

/** Whether a window of a layout is high enough to become two. */
function splits(layout, window) {
    const all = windowsOf(layout);
    return all.length < places && (all[window]?.height ?? 0) >= 2 * leastHeight;
}

/** Returns a layout with a window more, which has the lower half of another one. */
function split(layout, window) {
    const { place, row, height, program } = windowsOf(layout)[window], half = Math.floor(height / 2);
    const rows = placesOf(layout)[place].slice();
    rows.splice(row, 1, { height: height - half, program: program }, { height: half, program: "" });
    return put(layout, place, rows);
}

/** Whether a window of a layout has another above or below it. */
function joins(layout, window) {
    const one = windowsOf(layout)[window];
    return one !== undefined && placesOf(layout)[one.place].length > 1;
}

/** Returns a layout where a window has the room of the one below it too, or as the last one of that above it. */
function joined(layout, window) {
    const { place, row, program } = windowsOf(layout)[window], rows = placesOf(layout)[place].slice();
    const at = Math.min(row, rows.length - 2);
    rows.splice(at, 2, { height: rows[at].height + rows[at + 1].height, program: program });
    return put(layout, place, rows);
}

// Returns a layout with the heights in the place of a window changed by `change`, which is given them and the row of
// the window.
function heightened(layout, window, change) {
    const { place, row } = windowsOf(layout)[window], rows = placesOf(layout)[place];
    const heights = change(rows.map(one => one.height), row);
    return put(layout, place, rows.map((one, at) => ({ height: heights[at], program: one.program })));
}

/** Returns a layout with the border under a window moved down by some percents, which the one below gives or takes. */
function lowered(layout, window, by) {
    return heightened(layout, window, (heights, row) => dragged(heights, row, by, leastHeight));
}

/** Returns a layout with another height for a window. Those below it, and then above, give or take the difference. */
function raised(layout, window, height) {
    return heightened(layout, window, (heights, row) => resized(heights, row, height, leastHeight));
}

/** Returns the largest height that a window of a layout can have beside the others in its place. */
function highest(layout, window) {
    return largest(placesOf(layout)[windowsOf(layout)[window].place], leastHeight);
}

/** Returns the number of the window in a place and row of a layout, or of the nearest where there is none. */
function windowAt(layout, place, row) {
    const at = Math.max(0, Math.min(place, layout.widths.length - 1));
    const last = Math.max(0, row);
    return windowsOf(layout).filter(one => one.place < at || one.place === at && one.row <= last).length - 1;
}

/** Returns the settings with another name for a layout, which the workspaces go on to use. */
function renamed(values, name, next) {
    return {
        stripLayouts: values.stripLayouts.map(one => one.name === name
            ? made(next, one.widths, placesOf(one), one) : one),
        stripUses: values.stripUses.map(one => one.layout === name ? { name: one.name, layout: next } : one)
    };
}

/** Returns the settings without a layout. */
function removed(values, name) {
    return {
        stripLayouts: values.stripLayouts.filter(one => one.name !== name),
        stripUses: values.stripUses.filter(one => one.layout !== name)
    };
}

/** Returns a name that no layout has, as Names.freeName finds it. */
function freeName(values, base, from) {
    return Names.freeName(values.stripLayouts, base, from);
}

/** Returns why a layout cannot have a name, as a sentence, or an empty text. */
function refusal(values, name) {
    return named(values, name) ? qsTr("There is a layout \"%1\" already.").arg(Files.Listing.shown(name))
        : isName(name) ? "" : qsTr("A name has up to 60 letters, some of them to be seen, and does not begin with a dash.");
}

/** Returns the command that uses a layout on the workspace in use, for a key. */
function command(name) {
    return `mgem layout '${name.replace(/'/g, "'\\''")}'`;
}
