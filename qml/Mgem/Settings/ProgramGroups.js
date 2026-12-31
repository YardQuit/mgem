// SPDX-License-Identifier: GPL-3.0-or-later
// The groups that programs are shown in: the categories, by what their .desktop files say, and the collections that
// a person makes. Both are kept in settings.json, and what changes them here returns what to save there.
.pragma library
.import Mgem.Files as Files
.import "Names.js" as Names

// The most collections, programs in one, and programs put in another category by hand.
const most = 64;
const mostPrograms = 500;
const mostMoved = 500;

/** The categories, in the order they are listed in. */
const categories = ["internet", "office", "graphics", "media", "games", "development", "system", "settings",
    "utilities", "other"];

// The main categories of the menu specification that have one here. Education and Science have none.
const mains = {
    Network: "internet", Office: "office", Graphics: "graphics", AudioVideo: "media", Audio: "media",
    Video: "media", Game: "games", Development: "development", System: "system", Settings: "settings",
    Utility: "utilities"
};

/** Returns the name of a category, as it is shown. */
function label(category) {
    return {
        internet: qsTr("Internet"), office: qsTr("Office"), graphics: qsTr("Graphics"),
        media: qsTr("Sound and video"), games: qsTr("Games"), development: qsTr("Development"),
        system: qsTr("System"), settings: qsTr("Settings"), utilities: qsTr("Utilities"), other: qsTr("Other")
    }[category] ?? "";
}

/**
 * Returns the category of a program by the `Categories` of its .desktop file, as a list. A game is one whatever else
 * it says, such as a store that is in Network too, and settings are settings, though often in System as well. Else the
 * first main category that is named decides. Utility only does when there is no other, since editors and tools for
 * programmers often name it first.
 */
function category(named) {
    const found = Array.from(named ?? []).filter(name => Object.prototype.hasOwnProperty.call(mains, name));
    const first = found.includes("Game") ? "Game" : found.includes("Settings") ? "Settings"
        : found.find(name => name !== "Utility") ?? found[0];
    return first ? mains[first] : "other";
}

/** Returns a name as a collection can have it, cut to the longest, or null when nothing in it would be seen. */
function cut(name) {
    if (typeof name !== "string")
        return null;
    const short = Names.cut(name);
    return Names.seen(short) ? short : null;
}

// What an id is, to be read back from the file it is written to.
const idForm = /^[^\x00-\x1f\x7f]{1,255}$/;

/** Whether the id of a program can be kept: up to 255 letters, without control signs. */
function readable(id) {
    return typeof id === "string" && idForm.test(id);
}

// Returns each thing of a list once.
function once(list) {
    return Array.from(new Set(list));
}

/** Returns the ids of a collection from what a file has for them: each once, and no more than the most. */
function ids(given) {
    if (!Array.isArray(given))
        return [];
    return once(given.filter(readable)).slice(0, mostPrograms);
}

/** Returns the collection with a name, or null. */
function named(values, name) {
    return Names.named(values.collections, name);
}

/** Returns a name that no collection has: `base` with the first free number. */
function freeName(values, base) {
    return Names.freeName(values.collections, base, 1);
}

/**
 * Returns why a collection cannot have a name, as a sentence, or an empty text. `before` is the name it has, or
 * empty for a new one.
 */
function refusal(values, name, before) {
    return name !== before && named(values, name)
        ? qsTr("There is a collection \"%1\" already.").arg(Files.Listing.shown(name))
        : cut(name) === name ? "" : qsTr("A name has up to 60 letters, some of them to be seen.");
}

// Returns the settings with each collection, or the one called `name`, as `change` makes it.
function each(values, name, change) {
    return { collections: values.collections.map(one => one.name === name ? change(one) : one) };
}

/**
 * Returns the settings with a new collection, which has the programs `given`, or null when that would be more
 * collections, or programs in one, than are kept.
 */
function added(values, name, given) {
    const programs = once(given.filter(readable));
    if (values.collections.length >= most || programs.length > mostPrograms)
        return null;
    return { collections: values.collections.concat({ name: name, programs: programs }) };
}

/** Returns the settings with another name for a collection. */
function renamed(values, name, next) {
    return each(values, name, one => ({ name: next, programs: one.programs }));
}

/** Returns the settings without a collection. */
function removed(values, name) {
    return { collections: values.collections.filter(one => one.name !== name) };
}

/** Returns the settings with a collection one place up, with `by` -1, or down, with 1. */
function moved(values, name, by) {
    const list = values.collections.slice(), from = list.findIndex(one => one.name === name), to = from + by;
    if (from >= 0 && to >= 0 && to < list.length)
        list.splice(to, 0, ...list.splice(from, 1));
    return { collections: list };
}

/** Returns the settings with the programs `given` in a collection too, or null when it cannot hold them all. */
function put(values, name, given) {
    const programs = once((named(values, name)?.programs ?? []).concat(given.filter(readable)));
    return programs.length > mostPrograms ? null : each(values, name, one => ({ name: name, programs: programs }));
}

/** Returns the settings with the programs `given` no longer in a collection. */
function taken(values, name, given) {
    return each(values, name, one => ({ name: name, programs: one.programs.filter(id => !given.includes(id)) }));
}

/** Whether all of the programs `given` are in a collection. */
function holds(values, name, given) {
    const found = named(values, name);
    return found !== null && given.every(id => found.programs.includes(id));
}

/** Returns the categories that programs were put in by hand, by their ids. */
function byHand(values) {
    const found = new Map();
    for (const one of values.programCategories)
        if (categories.includes(one.category))
            found.set(one.name, one.category);
    return found;
}

/**
 * Returns the settings with `programs`, each with its `value`, the id, and its own `category`, put in another
 * category. In its own, or with an empty text, nothing is kept of it. Null when more would be kept than can be.
 */
function categorized(values, programs, category) {
    const theirs = new Set(programs.map(one => one.value));
    const others = values.programCategories.filter(one => !theirs.has(one.name));
    const more = programs
        .filter(one => readable(one.value) && category !== "" && category !== one.category)
        .map(one => ({ name: one.value, category: category }));
    const moved = others.concat(more);
    return moved.length > mostMoved ? null : { programCategories: moved };
}

/**
 * Returns the `programs` of each group: `all`, those of each category, by its name in `category`, and those of each
 * collection, by its name in `collection`. What is in a collection and not installed is left out.
 */
function groups(values, programs) {
    const hand = byHand(values), category = new Map(categories.map(name => [name, []])), collection = new Map();
    for (const program of programs)
        category.get(hand.get(program.value) ?? program.category)?.push(program);
    for (const one of values.collections) {
        const wanted = new Set(one.programs);
        collection.set(one.name, programs.filter(program => wanted.has(program.value)));
    }
    return { all: programs, category: category, collection: collection };
}
