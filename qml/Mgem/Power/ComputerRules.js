// SPDX-License-Identifier: GPL-3.0-or-later
// What logind tells of the computer, and what stands in the way of restarting it or shutting it down.
.pragma library

/**
 * Returns logind's answers by "suspend", "reboot" and "poweroff", from lines such as
 * `reboot {"type":"s","data":["yes"]}`. A line without an answer is left out.
 */
function answers(text) {
    const found = {};
    for (const line of text.split("\n")) {
        const [, what, said] = /^(suspend|reboot|poweroff) .*\["([a-z-]+)"\]/.exec(line) ?? [];
        if (what)
            found[what] = said;
    }
    return found;
}

/** Whether logind's \a answer leaves something to choose. Without an answer it does: logind says no later then. */
function possible(answer) {
    return answer !== "no" && answer !== "na";
}

/**
 * Returns who else is logged in, as `others`, and what holds off a shutdown, as `blockers` with `who` and `why`.
 * \a text has the number of the person's account on the first line, what ListInhibitors answers on the second,
 * and then what `loginctl show-session` says of each session, with an empty line after each. Returns null for
 * what cannot be read, so that nothing is taken to be free when logind was not heard.
 */
function obstacles(text) {
    const lines = text.split("\n"), own = Number(lines[0]);
    let held;
    try {
        held = JSON.parse(lines[1]).data[0];
    } catch (error) {
        return null;
    }
    if (lines[0] === "" || !Array.isArray(held))
        return null;
    const others = [];
    for (const block of lines.slice(2).join("\n").split("\n\n")) {
        const told = {};
        for (const line of block.split("\n"))
            told[line.slice(0, line.indexOf("="))] = line.slice(line.indexOf("=") + 1);
        // The login screen and systemd's own manager are no persons.
        if (told.Class?.startsWith("user") && told.State !== "closing" && Number(told.User) !== own
                && !others.includes(told.Name))
            others.push(told.Name);
    }
    // logind passes over a weak block of the person's own.
    const blockers = held.filter(([what, , , mode, user]) => what.split(":").includes("shutdown")
            && (mode === "block" || (mode === "block-weak" && user !== own)))
        .map(([, who, why]) => ({ who: who, why: why }));
    return { others: others, blockers: blockers };
}
