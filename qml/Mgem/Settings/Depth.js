// SPDX-License-Identifier: GPL-3.0-or-later
// How windows stand out from each other: the strength of their `shadow`, the dimming of the `others` that are not in
// use and of the window `behind` a question, in percent, and the width of the black `gap` around a window that lies
// over others. Each has a value for dark and one for light, and can have its own in Desktop, Strip or Grid.
//
// The settings keep what was chosen, in a list: { "name": "dark", "others": 20 } is for all modes, and
// { "name": "dark-strip", "gap": 4 } for Strip alone.
.pragma library

/** The modes that can have values of their own. */
const modes = ["desktop", "strip", "grid"];

/** The limits of each value, `from` and `to`. */
const limits = {
    shadow: { from: 0, to: 60 }, others: { from: 0, to: 60 }, behind: { from: 0, to: 60 }, gap: { from: 0, to: 8 }
};

const usual = {
    light: { shadow: 22, others: 8, behind: 25, gap: 0 },
    dark: { shadow: 22, others: 14, behind: 40, gap: 0 }
};

function nameOf(dark, mode) {
    return (dark ? "dark" : "light") + (mode ? "-" + mode : "");
}

function within(limit, given) {
    return Number.isFinite(given) ? Math.max(limit.from, Math.min(limit.to, Math.round(given))) : null;
}

/** What Look.js checks each entry of the list by. */
const entryRules = Object.keys(limits).reduce((rules, name) =>
    Object.assign(rules, { [name]: { value: undefined, made: given => within(limits[name], given) } }),
    { name: { value: "", form: new RegExp(`^(dark|light)(-(${modes.join("|")}))?$`) } });

/** What Look.js checks the older settings by, which had one value of each for dark and light. */
const olderRules = {
    shadow: entryRules.shadow,
    dimOthers: entryRules.others
};

/** Returns the list from these older settings, or undefined where nothing was set. */
function older(found) {
    const set = JSON.parse(JSON.stringify({ shadow: found.shadow, others: found.dimOthers }));
    return Object.keys(set).length === 0 ? undefined
        : [false, true].map(dark => Object.assign({ name: nameOf(dark, "") }, set));
}

function entry(list, dark, mode) {
    return list.find(one => one.name === nameOf(dark, mode)) ?? {};
}

/** Whether a mode has its own value of what is called `name`. */
function isOwn(list, dark, mode, name) {
    return entry(list, dark, mode)[name] !== undefined;
}

/** Returns all four values that hold in a mode, or with "" those for all modes. */
function valuesIn(list, dark, mode) {
    const values = {};
    for (const name of Object.keys(limits))
        values[name] = (mode ? entry(list, dark, mode)[name] : undefined) ?? entry(list, dark, "")[name]
            ?? usual[dark ? "dark" : "light"][name];
    return values;
}

/** Returns the list with some values of a mode changed, or with "" those for all. An undefined one is taken out. */
function changed(list, dark, mode, changes) {
    const next = Object.assign({ name: nameOf(dark, mode) }, entry(list, dark, mode), changes);
    const kept = Object.keys(limits).some(name => next[name] !== undefined);
    return list.filter(one => one.name !== next.name).concat(kept ? [next] : []);
}
