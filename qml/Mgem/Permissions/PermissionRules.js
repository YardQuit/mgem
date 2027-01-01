// SPDX-License-Identifier: GPL-3.0-or-later
// How what programs may do is shown.
.pragma library

// What holds where the portal keeps nothing of a kind, by mgem-permissions' names. For the others it asks once.
const unset = { sharing: "ask", control: "ask", location: "ask", notices: "yes", background: "yes" };

// A screen is shared in the program's own question, so the page can only take these back.
const notGiven = ["sharing", "control"];

/** Returns whether the person can choose a `value` for a `leave` as it is now. */
function offered(leave, value) {
    return value !== "yes" || leave.value === "yes" || !notGiven.includes(leave.kind);
}

/**
 * Returns the programs as `shown` with what is kept `now`, both as Permissions has them, so that nothing that is shown
 * moves away under the pointer: what is no longer kept stays with what holds without it, and what is new comes last,
 * also when its program is there already.
 */
function steady(shown, now) {
    const coming = now.map(program => ({ id: program.id, leaves: program.leaves.slice() }));
    const kept = (shown ?? []).map(program => ({
        id: program.id,
        leaves: program.leaves.map(leave => {
            const leaves = coming.find(one => one.id === program.id)?.leaves ?? [];
            const at = leaves.findIndex(one => one.kind === leave.kind);
            return at >= 0 ? leaves.splice(at, 1)[0] : Object.assign({}, leave, { value: unset[leave.kind] ?? "" });
        })
    }));
    return kept.concat(coming.filter(program => program.leaves.length > 0));
}
