// SPDX-License-Identifier: GPL-3.0-or-later
// The saved layouts of Strip. A layout is a name and the widths of windows side by side, in whole percents of the
// screen that make 100 together. What changes something returns the settings to save and leaves those it was given.
.pragma library
.import "Names.js" as Names
.import Mgem.Files as Files

/** The smallest width. Hyprland makes no column narrower. */
const least = 5;
/** How many windows a layout can have side by side. */
const places = 100 / least;
/** How many layouts can be saved. */
const most = 40;

// What the widths make together.
const whole = 100;
// One line, with no space at its ends. A name goes to "mgem layout", where a dash would begin an option.
const nameForm = /^[^\x00-\x1f\x7f\s-]([^\x00-\x1f\x7f]{0,58}[^\x00-\x1f\x7f\s])?$/;

function sum(numbers) {
    return numbers.reduce((all, one) => all + one, 0);
}

/** Returns widths in proportion to some `parts`, numbers above 0, none of them below the smallest width. */
function shared(parts) {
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

/** Returns as many equal widths as `count`, or nearly equal ones. */
function equal(count) {
    return shared(Array.from({ length: count }, () => 1));
}

/** Returns the widths with the border after a place moved by some percents, which one side takes from the other. */
function dragged(widths, place, by) {
    const next = widths.slice();
    const step = Math.max(least - widths[place], Math.min(widths[place + 1] - least, Math.round(by)));
    next[place] += step;
    next[place + 1] -= step;
    return next;
}

/** Returns the largest width that a place can have beside the others. */
function largest(widths) {
    return whole - least * (widths.length - 1);
}

/**
 * Returns the widths with that of one place set. The next place gives or takes the difference, or for the last one
 * the place before it, and the ones beyond give when that has no more.
 */
function resized(widths, place, width) {
    const next = widths.slice(), others = widths.map((_, other) => other);
    let wanted = Math.max(least, Math.min(largest(widths), Math.round(width))) - widths[place];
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

/** Returns the settings with one layout more. */
function added(values, name, widths) {
    return { stripLayouts: values.stripLayouts.concat({ name: name, widths: widths }) };
}

/** Returns the settings with other widths for a layout. */
function edited(values, name, widths) {
    return { stripLayouts: values.stripLayouts.map(one => one.name === name ? { name: name, widths: widths } : one) };
}

/** Returns the settings with another name for a layout, which the workspaces go on to use. */
function renamed(values, name, next) {
    return {
        stripLayouts: values.stripLayouts.map(one => one.name === name ? { name: next, widths: one.widths } : one),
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
