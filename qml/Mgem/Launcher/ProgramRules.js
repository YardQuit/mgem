// SPDX-License-Identifier: GPL-3.0-or-later
// Finds programs by what is typed and by what they open, and reads how they are started.
.pragma library
.import Mgem.Files as Files

// How well a program fits a word, 0 for not at all.
function fit(item, word) {
    const name = item.name.toLowerCase();
    if (name.startsWith(word))
        return 4;
    if (name.split(/[^\p{L}\p{N}]+/u).some(part => part.startsWith(word)))
        return 3;
    if (name.includes(word))
        return 2;
    return [item.detail, item.words, item.value].join("\n").toLowerCase().includes(word) ? 1 : 0;
}

/**
 * Returns the programs in which all words of `text` are found, the best first. A name that begins
 * with a word is better than one that has it further on, and a name better than what is said about
 * the program. Those that fit equally well keep their order. Without a word all are returned.
 */
function ranked(items, text) {
    const words = text.toLowerCase().split(/\s+/).filter(word => word);
    return items.map((item, place) => ({ item, place, fits: words.map(word => fit(item, word)) }))
        .filter(found => found.fits.every(fit => fit > 0))
        .map(found => Object.assign(found, { sum: found.fits.reduce((sum, fit) => sum + fit, 0) }))
        // Qt's sort does not keep the order of equals.
        .sort((one, other) => other.sum - one.sum || one.place - other.place)
        .map(found => found.item);
}

/**
 * Returns the words of an Exec line as it stands in a .desktop file, with its codes, such as %f. What is in
 * quotes is one word. The rules are those of the Desktop Entry Specification.
 */
function words(exec) {
    const signs = { s: " ", n: "\n", t: "\t", r: "\r", "\\": "\\" };
    const line = exec.replace(/\\(.)/g, (all, sign) => signs[sign] ?? all);
    const found = [];
    let word = null;
    for (const part of line.match(/"(?:[^"\\]|\\[^])*"|'[^']*'|\\[^]|[^\s"'\\]+|\s+|[^]/g) ?? []) {
        if (/^\s/.test(part)) {
            if (word !== null)
                found.push(word);
            word = null;
        } else if (part.length > 1 && /^["']/.test(part)) {
            const within = part.slice(1, -1);
            word = (word ?? "") + (part[0] === '"' ? within.replace(/\\(["`$\\])/g, "$1") : within);
        } else {
            word = (word ?? "") + part.replace(/^\\([^])/, "$1");
        }
    }
    return word === null ? found : [...found, word];
}

// Returns the letters of the codes in a word, such as "f" for "--file=%f".
function codes(word) {
    return (word.match(/%./g) ?? []).map(code => code[1]).join("");
}

/** Returns what files a program takes by its Exec line: "uri" for those anywhere, "path" for those with a path, or "". */
function takes(exec) {
    const all = words(exec).map(codes).join("");
    return /[uU]/.test(all) ? "uri" : /[fF]/.test(all) ? "path" : "";
}

/**
 * Returns the commands, each a list of words, that start a program with files. There is one for each file when the
 * program takes one at a time. A file stands in them as its URI between two bytes 1, which start.sh turns into its
 * path. `name` and `icon` are the program's own.
 */
function commands(exec, uris, name, icon) {
    const all = words(exec), whole = /^%[FU]$/;
    const single = all.some(word => !whole.test(word) && /[fFuU]/.test(codes(word)));
    const expand = (word, given) => {
        if (whole.test(word))
            return given;
        if (word === "%i")
            return icon ? ["--icon", icon] : [];
        const text = word.replace(/%(.)/g, (_, code) => /[fFuU]/.test(code) ? given.join("") : { "%": "%", c: name }[code] ?? "");
        return text === "" && word !== "" ? [] : [text];
    };
    const files = uris.map(uri => "\x01" + uri + "\x01");
    return (single && files.length > 0 ? files.map(file => [file]) : [files])
        .map(given => [].concat(...all.map(word => expand(word, given))));
}

/**
 * Returns what kinds.sh told about files: their `type`, or "" when it is not known or they are not of one, whether
 * they are `mixed`, the `name` of the kind, the ids of the `usual` program and of those that `fit`, whether one is
 * `away`, without a path, and whether one may be a `program`.
 */
function kind(text) {
    const told = word => text.split("\n").filter(line => line.startsWith(word + " ")).map(line => line.slice(word.length + 1));
    const files = told("file").map(line => line.split(" ")), types = new Set(files.map(([type]) => type));
    const type = types.size === 1 && !types.has("none") ? files[0][0] : "";
    return {
        type, mixed: types.size > 1 && !types.has("none"), name: told("name")[0] ?? type, usual: told("usual")[0] ?? "", fit: told("fits"),
        away: files.some(([, , place]) => place === "away"),
        program: files.some(([type, runs]) => Files.Listing.isProgram(type, runs !== "FALSE"))
    };
}

/**
 * Returns those of the programs that can be given files of a `kind`, as `kind` returns it: the usual one first,
 * then those that say they open them, then the others. Each has `usual` or `fits` set if it is so.
 */
function openers(programs, kind) {
    const usual = item => item.value === kind.usual, fits = item => usual(item) || kind.fit.includes(item.value);
    const able = programs.filter(item => item.takes === "uri" || item.takes === "path" && !kind.away)
        .map(item => Object.assign({}, item, { usual: usual(item), fits: fits(item) }));
    return [...able.filter(usual), ...able.filter(item => item.fits && !item.usual), ...able.filter(item => !item.fits)];
}
