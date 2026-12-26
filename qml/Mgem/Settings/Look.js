// SPDX-License-Identifier: GPL-3.0-or-later
// Reads the settings file and theme files, both JSON, and checks what they say.
// A theme may come from anyone, and other programs' settings are made from it, so
// nothing passes on unchecked.
.pragma library

const colour = /^#[0-9a-fA-F]{6}$/;
const themeId = /^[a-z0-9][a-z0-9_-]{0,63}$/;
const plain = /^[^\x00-\x1f\x7f"\\]{1,100}$/;

const settingRules = {
    theme: { value: "st-green", form: themeId },
    font: { value: "Cascadia Mono NF", form: plain },
    fontSize: { value: 14, from: 10, to: 20 },
    corners: { value: 9, from: 0, to: 20 },
    shadow: { value: 22, from: 0, to: 60 },
    sheets: { value: 2, from: 1, to: 3 },
    gap: { value: 10, from: 0, to: 32 }
};

const themeRules = {
    name: { value: "ST Green", form: plain },
    paper: { value: "#ffffff", form: colour },
    ink: { value: "#000000", form: colour },
    desk: { value: "#4fc36b", form: colour },
    accent: { value: "#4fc36b", form: colour },
    accentInk: { value: "#000000", form: colour },
    dim: { value: "#767676", form: colour },
    frame: { value: "#ff5a1f", form: colour }
};

// Returns the JSON object in `text`, or null.
function objectIn(text) {
    try {
        const found = JSON.parse(text);
        return found && typeof found === "object" && !Array.isArray(found) ? found : null;
    } catch (error) {
        return null;
    }
}

function check(text, rules) {
    const found = objectIn(text), values = {}, problems = [];
    for (const key of Object.keys(rules)) {
        const rule = rules[key], given = found?.[key];
        values[key] = rule.value;
        if (given === undefined)
            continue;
        if (rule.form ? typeof given === "string" && rule.form.test(given) : typeof given === "number")
            values[key] = rule.form ? given : Math.round(Math.max(rule.from, Math.min(rule.to, given)));
        if (values[key] !== given)
            problems.push(`"${key}" cannot be ${JSON.stringify(given)}, so it is ${JSON.stringify(values[key])}`);
    }
    return { values: values, problems: problems, broken: !found };
}

/**
 * Returns the settings in the text of a settings file: `values`, with the usual
 * value for what is missing or wrong, `problems`, a sentence for each wrong one,
 * and `broken`, whether the text is no JSON object at all.
 */
function settings(text) {
    return check(text, settingRules);
}

/** Returns the name and colours in the text of a theme file, in the same form as `settings`. */
function theme(text) {
    return check(text, themeRules);
}

/** Returns the limits, `from` and `to`, of a setting that is a number. */
function limits(name) {
    return settingRules[name];
}

/** Whether a theme's file may have this name, without its ending. A path may not. */
function isThemeId(id) {
    return themeId.test(id);
}

/**
 * Returns the text of a settings file with some values changed. What MGEM does
 * not know stays in it. Returns null for a file that is broken, so that what
 * someone wrote is not lost.
 */
function changed(text, changes) {
    const found = text.trim() ? objectIn(text) : {};
    return found && JSON.stringify(Object.assign(found, changes), null, 4) + "\n";
}
