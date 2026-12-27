// SPDX-License-Identifier: GPL-3.0-or-later
// What systemctl says of the units of a service.
.pragma library

/**
 * Returns whether one of the units is \c on, whether one will be after a restart, \c later, and
 * whether the computer has any, \c present. \a text has a paragraph for each.
 */
function read(text) {
    const units = text.split(/\n\s*\n/).map(part => Object.assign({}, ...part.trim().split("\n").map(line => line.split("="))
        .map(([name, value]) => ({ [name]: value }))));
    return {
        on: units.some(unit => ["active", "reloading", "activating"].includes(unit.ActiveState)),
        later: units.some(unit => unit.UnitFileState === "enabled"),
        present: units.some(unit => ["loaded", "masked"].includes(unit.LoadState))
    };
}
