// SPDX-License-Identifier: GPL-3.0-or-later
// Tells which files are of a type that a program asks for. Its patterns come from that program, so however they are
// written, the work for one name grows only with its length and with theirs.
.pragma library

/** Whether files of every kind are of this type, as mgem-files-portal has it. */
function isAll(type) {
    return type.patterns.includes("*") || type.kinds.includes("*/*");
}

// What a star stands for among the parts of a pattern.
const star = null;

// Reads the set that begins at `at` in the letters of a pattern, such as [a-z] or [!0-9]. Returns it and the place
// after it, or null where none ends.
function readSet(letters, at) {
    let place = at + 1;
    const inverted = letters[place] === "!" || letters[place] === "^", ranges = [];
    if (inverted)
        place++;
    for (const first = place; place < letters.length; place++) {
        if (letters[place] === "]" && place > first)
            return { part: { inverted, ranges }, next: place + 1 };
        const from = letters[place];
        if (letters[place + 1] === "-" && place + 2 < letters.length && letters[place + 2] !== "]")
            place += 2;
        ranges.push([from, letters[place]]);
    }
    return null;
}

/** Returns the parts of a pattern: a letter each, `true` for any letter, a set of letters, or the star. */
function parts(pattern) {
    const letters = [...pattern], found = [];
    for (let at = 0; at < letters.length; at++) {
        const letter = letters[at], set = letter === "[" ? readSet(letters, at) : null;
        if (set) {
            found.push(set.part);
            at = set.next - 1;
        } else if (letter === "*") {
            if (found.length === 0 || found[found.length - 1] !== star)
                found.push(star);
        } else if (letter === "?") {
            found.push(true);
        } else if (letter === "\\" && at + 1 < letters.length) {
            found.push(letters[++at]);
        } else {
            found.push(letter);
        }
    }
    return found;
}

function fitsOne(part, letter) {
    if (typeof part === "string")
        return part === letter;
    return part === true || part.inverted !== part.ranges.some(([from, to]) => letter >= from && letter <= to);
}

// Whether a name fits the parts of a pattern. Only the last star is ever tried anew, which is enough.
function fits(wanted, letters) {
    let part = 0, at = 0, lastStar = -1, from = 0;
    while (at < letters.length) {
        if (part < wanted.length && wanted[part] === star) {
            lastStar = part++;
            from = at;
        } else if (part < wanted.length && fitsOne(wanted[part], letters[at])) {
            part++;
            at++;
        } else if (lastStar >= 0) {
            part = lastStar + 1;
            at = ++from;
        } else {
            return false;
        }
    }
    return part === wanted.length || part === wanted.length - 1 && wanted[part] === star;
}

/** Returns a function that tells whether an item, as Listing.parse returns it, is of this type. Every folder is. */
function test(type) {
    if (isAll(type))
        return () => true;
    const kinds = new Set(type.kinds), patterns = type.patterns.map(parts);
    // Most patterns are only an ending, which is soon seen not to fit.
    const isEnding = wanted => wanted[0] === star && !wanted.includes(star, 1);
    const endings = patterns.filter(isEnding).map(wanted => wanted.slice(1));
    const others = patterns.filter(wanted => !isEnding(wanted));
    const ends = (letters, ending) => {
        const before = letters.length - ending.length;
        for (let at = ending.length - 1; at >= 0; at--)
            if (before < 0 || !fitsOne(ending[at], letters[before + at]))
                return false;
        return true;
    };
    return item => {
        if (item.folder || kinds.has(item.type) || kinds.has(item.type.replace(/\/.*/, "/*")))
            return true;
        const letters = [...item.name];
        return endings.some(ending => ends(letters, ending)) || others.some(wanted => fits(wanted, letters));
    };
}
