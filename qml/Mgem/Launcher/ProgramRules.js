// SPDX-License-Identifier: GPL-3.0-or-later
// Finds programs by what is typed and by what they open, and reads how they are started.
.pragma library
.import Mgem.Files as Files
.import Mgem.Toolkit as Toolkit

// How well a program fits a word, 0 for not at all.
function fit(item, word) {
    const name = Toolkit.Search.folded(item.name);
    if (name.startsWith(word))
        return 4;
    // Qt's engine does not know \p{L}.
    if (name.split(/[\s!-\/:-@[-`{-~]+/).some(part => part.startsWith(word)))
        return 3;
    if (name.includes(word))
        return 2;
    return Toolkit.Search.folded([item.detail, item.words, item.value].join("\n")).includes(word) ? 1 : 0;
}

/**
 * Returns the programs in which all words of `text` are found, the best first. A name that begins
 * with a word is better than one that has it further on, and a name better than what is said about
 * the program. Those that fit equally well keep their order. Case and accents do not count. Without a word all are
 * returned.
 */
function ranked(items, text) {
    const words = Toolkit.Search.folded(text).split(/\s+/).filter(word => word);
    return items.map((item, place) => ({ item, place, fits: words.map(word => fit(item, word)) }))
        .filter(found => found.fits.every(fit => fit > 0))
        .map(found => Object.assign(found, { sum: found.fits.reduce((sum, fit) => sum + fit, 0) }))
        // Qt's sort does not keep the order of equals.
        .sort((one, other) => other.sum - one.sum || one.place - other.place)
        .map(found => found.item);
}

// Returns the words of an Exec line as it stands in a .desktop file, by the rules of the Desktop Entry Specification.
// Each has its `text`, with its codes such as %f, and whether it is `plain`: without quotes and without signs that
// the specification wants in quotes.
function parse(exec) {
    const signs = { s: " ", n: "\n", t: "\t", r: "\r", "\\": "\\" };
    const line = exec.replace(/\\(.)/g, (all, sign) => signs[sign] ?? all);
    const found = [];
    let word = null;
    for (const part of line.match(/"(?:[^"\\]|\\[^])*"|'[^']*'|\\[^]|[^\s"'\\]+|\s+|[^]/g) ?? []) {
        if (/^\s/.test(part)) {
            word = null;
            continue;
        }
        if (word === null)
            found.push(word = { text: "", plain: true });
        word.plain = word.plain && !/["'\\><~|&;$*?#()`]/.test(part);
        if (part.length > 1 && part[0] === '"')
            word.text += part.slice(1, -1).replace(/\\(["`$\\])/g, "$1");
        else if (part.length > 1 && part[0] === "'")
            word.text += part.slice(1, -1);
        else
            word.text += part.replace(/^\\([^])/, "$1");
    }
    return found;
}

/** Returns the words of an Exec line. What is in quotes is one word. */
function words(exec) {
    return parse(exec).map(word => word.text);
}

// Returns the codes for files in a word, such as "f" for "--file=%f".
function codes(text) {
    return (text.match(/%./g) ?? []).map(code => code[1]).filter(code => /[fFuU]/.test(code)).join("");
}

/**
 * Returns what files a program takes by its Exec line: "uri" for those anywhere, "path" for those with a path, or "".
 * One with a file code in quotes takes none. The specification forbids that, and in a line for a shell the name of a
 * file would be read as a command.
 */
function takes(exec) {
    const asking = parse(exec).filter(word => codes(word.text) !== "");
    if (!asking.every(word => word.plain))
        return "";
    const all = asking.map(word => codes(word.text)).join("");
    return /[uU]/.test(all) ? "uri" : all !== "" ? "path" : "";
}

/** Whether a program takes one file at a time, so that it is started once for each. */
function single(exec) {
    return words(exec).some(word => codes(word) !== "" && !/^%[FU]$/.test(word));
}

/**
 * Returns the commands, each a list of words, that start a program with files, or none when it takes no files by
 * `takes`. There is one for each file when the program takes one at a time. A file stands in them as its URI between
 * two bytes 1, which start.sh turns into its path. `name` and `icon` are the program's own.
 */
function commands(exec, uris, name, icon) {
    if (uris.length > 0 && takes(exec) === "")
        return [];
    const expand = (word, given) => {
        if (/^%[FU]$/.test(word))
            return given;
        if (word === "%i")
            return icon ? ["--icon", icon] : [];
        const text = word.replace(/%(.)/g, (_, code) => /[fFuU]/.test(code) ? given.join("") : { "%": "%", c: name }[code] ?? "");
        return text === "" && word !== "" ? [] : [text];
    };
    const files = uris.map(uri => "\x01" + uri + "\x01"), all = words(exec);
    return (single(exec) && files.length > 0 ? files.map(file => [file]) : [files])
        .map(given => [].concat(...all.map(word => expand(word, given))));
}

/** Returns the place and the name of a picture from a line that icons.py told, or nothing for any other line. */
function pictureIn(line) {
    const [, place, name] = /^(\d{1,9}) ([0-9a-f]{64}-\d{1,9}x\d{1,9}\.png)$/.exec(line) ?? [];
    return name ? [Number(place), name] : [];
}

/**
 * Returns what `count` files are, by what Listing.facts read of them: their `type`, or "" when one is gone or no file
 * or they are not of one, whether they are `mixed`, whether one is `away`, without a path, and whether one may be a
 * `program`.
 */
function kind(facts, count) {
    // A server can say anything of its files.
    const known = facts.length >= count && facts.every(({ type }) =>
        /^[a-z][a-z-]*\/[A-Za-z0-9][A-Za-z0-9.+_-]*$/.test(type) && !/^(inode|x-scheme-handler)\//.test(type));
    const mixed = known && facts.some(({ type }) => type !== facts[0].type);
    return {
        mixed, type: known && !mixed ? facts[0].type : "", away: facts.some(({ here }) => !here),
        program: facts.some(({ type, runs }) => Files.Listing.isProgram(type, runs))
    };
}

/**
 * Returns what kinds.sh told about kinds of files, by the type of each: its `name` in words or "", and the ids of the
 * `usual` program, or "", of those that `fit` and of those that say they open this very kind, `says`. After a choice
 * they have too whether it `failed` to be written, and the file that goes `before` the one it is in, or "".
 */
function kindsIn(text) {
    const found = {};
    for (const part of text.split(/^type /m).slice(1)) {
        const [type, ...lines] = part.split("\n");
        const told = word => lines.filter(line => line.startsWith(word + " ")).map(line => line.slice(word.length + 1));
        found[type] = { name: told("name")[0] ?? "", usual: told("usual")[0] ?? "", fit: told("fits"), says: told("says"),
            failed: lines.includes("failed"), before: told("before")[0] ?? "" };
    }
    return found;
}

/**
 * Returns those of the programs that can be given files of a `kind`, with what `kind` returns and
 * `kindsIn` has for it: the usual one first, then those that say they open them, then the others. Each has `usual` or `fits` set if it is so.
 */
function openers(programs, kind) {
    const usual = item => item.value === kind.usual, fits = item => usual(item) || kind.fit.includes(item.value);
    const able = programs.filter(item => item.takes === "uri" || item.takes === "path" && !kind.away)
        .map(item => Object.assign({}, item, { usual: usual(item), fits: fits(item) }));
    return [...able.filter(usual), ...able.filter(item => item.fits && !item.usual), ...able.filter(item => !item.fits)];
}
