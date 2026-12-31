// SPDX-License-Identifier: GPL-3.0-or-later
// What logind tells of the computer, what stands in the way of restarting it or shutting it down, and what is
// said to the person about that. "what" is "suspend", "reboot" or "poweroff" throughout.
.pragma library
.import "../Files/Listing.js" as Listing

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

// A name or a reason that a program or an account has chosen for itself, as it goes into a sentence: on one
// line, without what would turn the words around it, and not so long that it pushes them away.
function one(text) {
    return Array.from(Listing.shown(String(text))).slice(0, 200).join("");
}

// One of the person's own sessions, as they would know it, from what logind says of it.
function place(told) {
    if (told.Remote === "yes") {
        const from = one(told.RemoteHost ?? "");
        const how = told.Service === "sshd" ? "ssh" : qsTr("a remote login");
        return from ? qsTr("%1 from %2").arg(how).arg(from) : how;
    }
    return one(told.TTY ?? "") || qsTr("another session");
}

/**
 * Returns who else is logged in, as `others`, what holds off a shutdown, as `blockers` with `who`, `why` and
 * `process`, and where the person is logged in besides, as `own`. Those are their sessions but the one with the
 * number `current`; without that number they cannot be told apart and none is named. `text` has the number of the person's account on the first line, what
 * ListInhibitors answers on the second, and then what `loginctl show-session` says of each session, with an
 * empty line after each. Returns null for what cannot be read, so that nothing is taken to be free when logind
 * was not heard.
 */
function obstacles(text, current) {
    const lines = text.split("\n"), account = Number(lines[0]);
    let held;
    try {
        held = JSON.parse(lines[1]).data[0];
    } catch (error) {
        return null;
    }
    if (lines[0] === "" || !Array.isArray(held))
        return null;
    const others = [], own = [];
    for (const block of lines.slice(2).join("\n").split("\n\n")) {
        const told = {};
        for (const line of block.split("\n"))
            told[line.slice(0, line.indexOf("="))] = line.slice(line.indexOf("=") + 1);
        // The login screen and systemd's own manager are no persons.
        const theirs = Number(told.User) !== account;
        if (!told.Class?.startsWith("user") || told.State === "closing"
                || (!theirs && (!current || told.Id === current)))
            continue;
        const list = theirs ? others : own, named = theirs ? one(told.Name) : place(told);
        if (!list.includes(named))
            list.push(named);
    }
    // logind passes over a weak block of the person's own.
    const blockers = held.filter(([what, , , mode, user]) => what.split(":").includes("shutdown")
            && (mode === "block" || (mode === "block-weak" && user !== account)))
        .map(([, who, why, , , process]) => ({ who: one(who), why: one(why), process: process }));
    return { others: others, blockers: blockers, own: own };
}

/** Returns the title of the windows that are about `what`, or about logging out, "logout". */
function title(what) {
    return ({ logout: qsTr("Log out"), suspend: qsTr("Suspend"), reboot: qsTr("Restart"),
        poweroff: qsTr("Shut down") })[what];
}

/**
 * Returns what is asked before the session ends, for "logout", "reboot" or "poweroff", with a word on files
 * when they are being `copying`, on the number of `hidden` windows, which close like the others, and on the person's
 * other sessions, as `obstacles` returned them in `own`.
 */
function question(what, copying, hidden, own) {
    const asked = ({ logout: qsTr("Log out now?"), reboot: qsTr("Restart the computer now?"),
        poweroff: qsTr("Shut down the computer now?") })[what];
    // A copy can go on after a logout, but not through a shutdown.
    const broken = ({ logout: qsTr("Logging out can break that off."), reboot: qsTr("Restarting breaks that off."),
        poweroff: qsTr("Shutting down breaks that off.") })[what];
    return asked + " " + qsTr("Programs are closed, and what is not saved in them is lost.")
        + (copying ? "\n\n" + qsTr("Files are still being copied.") + " " + broken : "")
        + (hidden === 0 ? "" : "\n\n" + (hidden === 1 ? qsTr("One window is hidden.")
            : qsTr("%1 windows are hidden.").arg(hidden)))
        + (own.length > 0 ? "\n\n" + qsTr("Also logged in as you: %1. That ends too.").arg(own.join(", ")) : "");
}

/**
 * Returns what is said while logind has not answered. With `told` it has been asked to restart or shut down, which
 * can no longer be let go of.
 */
function asking(what, told) {
    if (told) {
        const act = what === "reboot" ? qsTr("restart") : qsTr("shut down");
        return qsTr("The system has been told to %1 the computer, and has not answered yet.").arg(act) + " "
            + qsTr("Closing this window stops nothing.");
    }
    return ({ suspend: qsTr("Asking the system whether the computer can be suspended..."),
        reboot: qsTr("Asking the system whether the computer can be restarted..."),
        poweroff: qsTr("Asking the system whether the computer can be shut down...") })[what] ?? "";
}

function refused(what, reasons) {
    return (what === "reboot" ? qsTr("The computer is not restarted, and nothing was closed.")
        : qsTr("The computer is not shut down, and nothing was closed.")) + "\n\n" + reasons.join("\n");
}

/**
 * Returns why there is no restart or shutdown, where `found` is what `obstacles` returned. Returns an empty text
 * when nothing stands in the way. Persons and programs are not called by
 * name without `named`, where anyone can read it.
 */
function inTheWay(what, found, named = true) {
    if (!found)
        return refused(what, [qsTr("logind does not answer.")]);
    if (!named) {
        const some = (found.others.length > 0 ? [qsTr("Somebody is logged in.")] : [])
            .concat(found.blockers.length > 0 ? [qsTr("A program holds it off.")] : []);
        return some.length > 0 ? refused(what, some) : "";
    }
    const reasons = found.blockers.map(held => qsTr("%1 (process %2) holds it off: %3").arg(held.who)
        .arg(held.process).arg(held.why));
    if (reasons.length > 0)
        reasons.push(qsTr("End what holds it off first."));
    if (found.others.length > 0)
        reasons.unshift(qsTr("Also logged in: %1").arg(found.others.join(", ")));
    return reasons.length > 0 ? refused(what, reasons) : "";
}

/**
 * Returns why there is no restart or shutdown after it was asked for: `denied` is the status of pkcheck when the
 * permission was not given, and 0 when logind was asked. `said` is what was written meanwhile.
 */
function refusedBy(what, denied, said) {
    const words = one(said.trim().replace(/^Call failed: /, ""));
    // timeout(1) ends pkcheck so when the question for a password is left without an answer.
    if (denied === 124)
        return refused(what, [qsTr("It was not allowed: no password was given.")]);
    if (denied)
        return refused(what, [words ? qsTr("It was not allowed: %1").arg(words) : qsTr("It was not allowed.")]);
    if (/timed out/i.test(words))
        return refused(what, [qsTr("logind does not answer.")]);
    return refused(what, [words ? qsTr("logind refuses: %1").arg(words) : qsTr("logind refuses.")]);
}
