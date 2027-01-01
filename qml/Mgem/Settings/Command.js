// SPDX-License-Identifier: GPL-3.0-or-later
// What "mgem settings", "get", "set" and "unset" answer. The settings and what each can be are those of Look.js.
// Names and values come from a command line and from a file that anyone may have written, so nothing is printed
// with a control sign in it.
.pragma library
.import Mgem.Files as Files
.import "Look.js" as Look

// Words for what is set elsewhere than in settings.json, with where that is.
const elsewhere = [
    [["screens", "screen", "display", "displays", "resolution", "scale", "refresh"],
        "in the Control Panel, under Displays"],
    [["sound", "volume", "microphone"], "in the Control Panel, under Sound"],
    [["language", "locale", "timezone", "time", "date"], "in the Control Panel, under Region and time"],
    [["autostart", "programs", "defaults"], "in the Control Panel, under Programs"],
    [["shortcuts", "shortcut"], "by mgem-shortcuts"],
    [["network", "wifi"], "by mgem-network"],
    [["vpn"], "by mgem-vpn"],
    [["bluetooth"], "by mgem-bluetooth"],
    [["firewall"], "by mgem-firewall"],
    [["users"], "by mgem-users"],
    [["keys"], "by mgem-keys"],
    [["mode"], "by \"mgem mode\""],
    [["layout"], "by \"mgem layout\""]
];

// What stands for bytes that are no text, and half of a sign that takes two.
const noText = /\ufffd|[\ud800-\udbff](?![\udc00-\udfff])|(^|[^\ud800-\udbff])[\udc00-\udfff]/;

// Whether all the texts in a value are text, which can be written to a file as it is.
function isText(value) {
    if (typeof value === "string")
        return !noText.test(value);
    return !value || typeof value !== "object" || Object.keys(value).every(key => isText(value[key]));
}

// A value as it is typed after "mgem set", but for a list, which is JSON.
function typed(value) {
    return typeof value === "string" ? value : JSON.stringify(value);
}

// How many signs have to be changed to make one word of the other.
function distance(one, other) {
    let row = Array.from({ length: other.length + 1 }, (_, at) => at);
    for (let i = 1; i <= one.length; i++) {
        const next = [i];
        for (let j = 1; j <= other.length; j++)
            next.push(Math.min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (one[i - 1] === other[j - 1] ? 0 : 1)));
        row = next;
    }
    return row[other.length];
}

// Says that there is no setting of this name, with those that are near and where else it may be.
function unknown(name) {
    const word = name.toLowerCase().slice(0, 64);
    const near = Look.names().map(other => ({ name: other, far: distance(word, other.toLowerCase()) }))
        .filter(one => one.far <= 2 || word.length >= 4 && one.name.toLowerCase().includes(word))
        .sort((one, other) => one.far - other.far).slice(0, 4).map(one => one.name);
    const found = elsewhere.find(one => one[0].includes(word));
    return `there is no setting "${name}".` + (near.length ? ` Near it: ${near.join(", ")}.` : "")
        + (found ? ` That is set ${found[1]}.` : "") + " \"mgem settings\" lists them all.";
}

// A value of a setting from the text that was typed. What does not become one stays text, which the rules then refuse.
function parsed(rule, text) {
    if (typeof rule.value === "boolean")
        return text === "true" ? true : text === "false" ? false : text;
    if (typeof rule.value === "number")
        return /^-?[0-9]+(\.[0-9]+)?$/.test(text) ? Number(text) : text;
    if (!rule.each)
        return text;
    try {
        return JSON.parse(text);
    } catch (error) {
        return text;
    }
}

// What is wrong with a value that is to be set, or an empty text. A settings file may have more in an entry of a list
// than MGEM knows, but a command that does not know a word has most likely been given a wrong one.
function mistake(name, value) {
    const rule = Look.ruleOf(name);
    if (rule.each) {
        if (!Array.isArray(value))
            return `${name} is not changed, as that is no list in JSON.`;
        for (const entry of value) {
            if (!entry || typeof entry !== "object" || Array.isArray(entry))
                return `${name} is not changed, as an entry is not in { }.`;
            const strange = Object.keys(entry)
                .find(key => !Object.prototype.hasOwnProperty.call(rule.each, key));
            if (strange !== undefined)
                return `${name} is not changed, as an entry has "${strange}", which is not known.`;
        }
    }
    const problem = Look.problemsOf(name, value)[0];
    if (problem === undefined)
        return "";
    return rule.each
        ? `${name} is not changed: ${problem.replace(/, (so it is|which is|and the rest are) .*$/, "")}.`
        : `${name} cannot be ${JSON.stringify(value)}.`;
}

// The entries of a list as they are to be saved: what is known and not named is taken out of the entry that has the
// same name in the file.
function whole(rule, list) {
    return list.map(entry => Object.assign(
        Object.keys(rule.each).reduce((all, key) => Object.assign(all, { [key]: undefined }), {}), entry));
}

// The lines of "mgem settings".
function listing(values, usual, json) {
    const differs = name => JSON.stringify(values[name]) !== JSON.stringify(usual[name]);
    if (json) {
        const all = {};
        for (const name of Look.names()) {
            const kept = Look.ruleOf(name).kept;
            all[name] = { value: values[name], usual: usual[name], changed: differs(name), kept: kept };
        }
        return [JSON.stringify(all)];
    }
    return Look.names().map(name => {
        const kept = Look.ruleOf(name).kept;
        return `${differs(name) ? "*" : " "} ${name.padEnd(19)} ${values[name] === "" ? "\"\"" : typed(values[name])}`
            + (kept ? `  (kept by ${kept})` : "");
    });
}

/**
 * Returns the answer to a command on a settings file with this `text`. `asked` has the `command`: "settings", "get",
 * "set" or "unset", the `name` and `value` as typed, and `form`: "json", "values" or empty. The answer has the lines
 * to print, `out`, those for the errors, `errors`, whether the command has `failed`, and `changes` to save, or null.
 */
function answer(asked, text) {
    const found = Look.settings(text.trim() ? text : "{}"), usual = Look.settings("{}").values;
    const result = { out: [], errors: [], failed: false, changes: null };
    const done = () => ({ out: result.out.map(Files.Listing.spelled), errors: result.errors.map(Files.Listing.spelled),
        failed: result.failed, changes: result.changes });
    const fail = why => {
        result.errors.push(why);
        result.failed = true;
        return done();
    };
    const name = asked.name, rule = asked.command === "settings" ? null : Look.ruleOf(name);
    if (asked.command !== "settings" && !rule)
        return fail(unknown(name));
    // Reading says what is wrong in the file; a change is refused, if at all, by the one that saves.
    if (asked.command === "settings" || asked.command === "get" && asked.form !== "values") {
        if (found.broken)
            result.errors.push("settings.json is not valid JSON and is not used");
        else if (rule ? found.mistaken.includes(name) : found.problems.length)
            result.errors.push(...found.problems.filter(problem => !rule || problem.includes(`"${name}"`)));
    }
    switch (asked.command) {
    case "settings":
        result.out = listing(found.values, usual, asked.form === "json");
        break;
    case "get":
        if (asked.form === "values")
            result.out = Look.wordsOf(name);
        else
            result.out = [asked.form === "json" ? JSON.stringify(found.values[name]) : typed(found.values[name])];
        break;
    case "set": {
        if (rule.kept)
            return fail(`${name} is kept by ${rule.kept}, and is changed there.`
                + ` "mgem unset ${name}" puts the usual value back.`);
        const value = parsed(rule, asked.value);
        const why = mistake(name, value);
        if (why !== "")
            return fail(`${why} It is ${Look.right(name)}.`);
        if (!isText(value))
            return fail(`${name} is not changed, as that is not text.`);
        result.changes = { [name]: rule.each ? whole(rule, value) : value };
        break;
    }
    case "unset":
        // Where older settings would speak for a setting that is not there, the usual value is written.
        result.changes = { [name]: rule.older ? rule.value : undefined };
        break;
    }
    return done();
}
