// SPDX-License-Identifier: GPL-3.0-or-later
// What the page of an account says of it, and which of that can be changed. "known" is what Accounts knows: the "list"
// of accounts, the name of the "own" one, the "shells" that can be chosen, and the numbers of who is "active" now.
.pragma library

/** Returns whether somebody can log in with the password of this account, as far as that can be seen from here. */
function canLogIn(account, known) {
    return !account.locked && account.password === 0 && (known.shells.length === 0 || known.shells.includes(account.shell));
}

/** Returns whether no other administrator than this one can log in. */
function isLast(account, known) {
    return account.admin && !known.list.some(one => one.name !== account.name && one.admin && canLogIn(one, known));
}

/** Returns whether an account is neither removed nor locked nor made less than it is. mgem-service has the last word. */
function isKept(account, known) {
    return account.name === known.own || isLast(account, known);
}

const byAdministrator = "Takes an administrator's password.";
const change = { id: "", name: "Change..." };

function administrator(account, known) {
    const own = account.name === known.own;
    if (!account.admin)
        return ["An administrator can change everything on this computer and read every file. " + byAdministrator, { id: "admin" }];
    if (isLast(account, known))
        return [(own ? "You are the only administrator." : "No other administrator can log in.") + " Make somebody else one first."];
    return own ? ["Another administrator can change this for you."] : [byAdministrator, { id: "standard" }];
}

/**
 * Returns the facts of an account for its page, each with a "name", a "detail" and a "value" as PickList has them, the
 * "words" about it, and the "action" that changes it, or null. "moment" writes a time in seconds as text.
 */
function facts(account, known, moment) {
    const own = account.name === known.own;
    const mine = own ? "You can change this yourself." : byAdministrator;
    const fixed = "Cannot be changed here: files, settings and running programs go by it.";
    const fact = (value, name, detail, words, action) => ({ value: value, name: name, detail: detail, words: words, marked: false,
        action: action ? Object.assign({}, change, { id: value }, action) : null });
    return [
        fact("real", "Full name", account.real.trim() || "None", "It is shown on the login screen. " + mine, {}),
        fact("name", "Username", account.name, fixed),
        fact("number", "Number", String(account.id), fixed),
        fact("home", "Home folder", account.home, fixed),
        fact("admin", "Administrator", account.admin ? "Yes" : "No", ...administrator(account, known)),
        fact("groups", "Groups", account.groups.join(", ") || "None", "What else the account may use."),
        fact("shell", "Shell", account.shell.split("/").pop(), "The program that reads what is typed in a terminal: " + account.shell),
        fact("password", "Password", account.locked ? "None that works" : ["Set", "To be chosen at the next login"][account.password] ?? "None",
            mine, {}),
        fact("last", "Last login", known.active.includes(account.id) ? "Logged in now"
            : account.lastLogin > 0 ? moment(account.lastLogin) : "Not known", "When the person last logged in to this computer."),
        fact("locked", "Locked", account.locked ? "Yes" : "No", "While an account is locked its password does not work.")
    ];
}
