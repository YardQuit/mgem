// SPDX-License-Identifier: GPL-3.0-or-later
// The copy of a person's colours that MGEM's login screen is drawn in: a number for each of these, as in "#rrggbb".
// Red is what a wrong password is told in. AccountsService keeps them behind the number of the account, as
// session/org.mgem.LoginScreen.xml says.
.pragma library
.import Mgem.Toolkit as Toolkit
.import "Look.js" as Look

const names = ["paper", "ink", "desk", "accent", "accentInk", "dim", "red"];

/** Returns the numbers for the colours of a theme, as Look.dressed returns them. */
function numbers(colours) {
    const all = Object.assign({}, colours, { red: Toolkit.Palette.palette(colours).red });
    return names.map(name => parseInt(all[name].slice(1), 16));
}

/**
 * Returns the colours in a copy, as Look.dressed has them, or the usual ones by day without a whole copy. It can come
 * from someone who means harm to whoever stands at the login screen, so the texts can be read whatever is in it.
 */
function read(copy) {
    const given = {};
    names.forEach((name, i) => given[name] = "#" + Number(copy?.[i]).toString(16).padStart(6, "0"));
    // Dark ones go by the name of light here: which they are is told by the paper.
    const theme = Look.theme(copy?.length === names.length ? JSON.stringify({ light: given }) : Look.usualTheme, false);
    const found = Look.dressed(theme.values, Look.settings("{}").values);
    found.red = Toolkit.Palette.palette(found).red;
    for (const name of ["dim", "red"])
        found[name] = Toolkit.Contrast.readable(found[name], found, 3);
    if (Toolkit.Contrast.contrast(found.accentInk, found.accent) < 3)
        found.accentInk = Toolkit.Contrast.readableOn(found.accent, found);
    return found;
}
