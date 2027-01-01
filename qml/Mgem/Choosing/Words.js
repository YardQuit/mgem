// SPDX-License-Identifier: GPL-3.0-or-later
//
// What a window for files says of what another program wants.
.pragma library
.import Mgem.Files as Files

const fill = Files.Listing.fill, shown = Files.Listing.shown;

// What looks like quotes, single ones too, as two of those look like a double one.
const quotes = new RegExp("[\"'`\u00ab\u00b4\u00bb\u02b9-\u02bd\u02ca\u02cb\u02dd\u02ee\u030b\u030e\u05f3"
    + "\u05f4\u1cd3\u2018-\u201f\u2032-\u2037\u2039\u203a\u2057\u275b-\u275e\u2760\u276e\u276f\u2e42\u3003\u300a-\u300f"
    + "\u301d-\u301f\ua78b\ua78c\ufe41-\ufe44\uff02\uff07\uff40\uff62\uff63]+", "g");

/** Returns a text that can stand in double quotes without ending them: quotes of any kind in it become a single one. */
function quoted(text) {
    return text.replace(quotes, "'");
}

/**
 * Returns a path, as it is shown, made so short that `fits` says yes to it. It is cut in the middle, so that its
 * beginning and the name at its end are seen. Of a name that is too long itself both ends are seen.
 */
function shortened(path, fits) {
    if (fits(path))
        return path;
    const cut = Math.max(0, path.lastIndexOf("/")), way = [...path.slice(0, cut)], name = [...path.slice(cut)];
    const parted = (first, last) => first.join("") + "..." + last.join("");
    // The longest that fits of those that make returns for a number from 1 to most, or else the shortest.
    const longest = (make, most) => {
        let good = 1, bad = most + 1;
        while (bad - good > 1) {
            const half = Math.floor((good + bad) / 2);
            if (fits(make(half)))
                good = half;
            else
                bad = half;
        }
        return make(good);
    };
    const start = way.slice(0, 12), before = start.length > 0 ? [...start, "..."] : [];
    if (fits(parted(start, name)))
        return longest(count => parted(way.slice(0, count), name), way.length);
    return longest(count => parted([...before, ...name.slice(0, count)], name.slice(name.length - count)),
        Math.floor(name.length / 2));
}

/**
 * Returns the sentence that says what the program `asker` wants: `way`, as FilePicker has it, `several` or one, and the
 * `names` of files for a folder. What it is called by the program itself, `calling`, stands after that in quotes.
 */
function request(way, several, asker, names, calling) {
    const text = {
        open: several ? qsTr("%1 wants to open and change files.") : qsTr("%1 wants to open and change a file."),
        save: qsTr("%1 wants to save a file."),
        folder: several ? qsTr("%1 wants to read and change folders.") : qsTr("%1 wants to read and change a folder."),
        into: names.length === 1 ? qsTr("%1 wants to save a file into a folder.")
            : qsTr("%1 wants to save %2 files into a folder.")
    };
    return fill(text[way], asker, names.length)
        + (calling ? " " + fill(qsTr("It calls this \"%1\"."), quoted(calling)) : "");
}

// Some of the names, and how many more there are.
function few(names) {
    const most = 6, more = names.length - most;
    return names.slice(0, most).map(shown).join(", ") + (more > 0 ? fill(qsTr(" and %1 more"), more) : "");
}

/**
 * Returns what is said of the files with these `names` that go into a folder. Those that will be hidden come first, as
 * nobody sees them afterwards.
 */
function listed(names) {
    const hidden = names.filter(name => name.startsWith(".")), others = names.filter(name => !name.startsWith("."));
    return [
        hidden.length > 0 ? fill(qsTr("Hidden files, %1 of %2: %3."), hidden.length, names.length, few(hidden)) : "",
        others.length > 0 ? few(others) + "." : "",
        fill(qsTr("A name that the folder has already gets a number: %1"),
            shown(Files.Listing.besideName(names[0] ?? "", " (2)")))
    ].filter(text => text !== "").join(" ");
}
