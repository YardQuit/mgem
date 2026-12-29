// SPDX-License-Identifier: GPL-3.0-or-later
// Reads the file that says which build of MGEM this is, written by packaging/mgem.spec.
.pragma library

/** Returns the `version`, `build`, `commit` and `date` in the text of the file, each "" where it is not told. */
function read(text) {
    const found = { version: "", build: "", commit: "", date: "" };
    for (const line of text.split("\n")) {
        const at = line.indexOf("=");
        if (at > 0 && found.hasOwnProperty(line.slice(0, at)))
            found[line.slice(0, at)] = line.slice(at + 1).trim();
    }
    return found;
}

/** Returns the build on one line, such as "12, commit 1a2b3c4, 2026-12-29", or "" where none is told. */
function build(release) {
    return [release.build, release.commit && "commit " + release.commit, release.date].filter(part => part).join(", ");
}
