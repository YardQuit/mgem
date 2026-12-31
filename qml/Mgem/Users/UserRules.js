// SPDX-License-Identifier: GPL-3.0-or-later
// What the Users window shows of an account, and what may be done with it.
.pragma library

/** Returns an account as the window has it, from its \a path and the properties AccountsService gives. */
function account(path, properties) {
    return {
        path: path,
        id: Number(properties.Uid),
        name: String(properties.UserName ?? ""),
        real: String(properties.RealName ?? ""),
        admin: properties.AccountType === 1,
        locked: properties.Locked === true,
        home: String(properties.HomeDirectory ?? ""),
        system: properties.SystemAccount === true
    };
}

/** Returns what is written beside an account. \a own is the name of the one in use. */
function detail(account, own) {
    return [account.name === own ? "You" : "", account.locked ? "Password locked" : "", account.admin ? "Administrator" : ""]
        .filter(part => part).join(", ");
}

/**
 * Returns what an account is called in the list: the full name with the username, or the username with a word that there
 * is no full name. A full name that was set elsewhere can have any length, so a long one is cut.
 */
function title(account) {
    const real = account.real.trim();
    return real === "" ? account.name + " (no full name)"
        : (real.length > 100 ? real.slice(0, 100) + "..." : real) + " (" + account.name + ")";
}

/**
 * Returns the actions for an account. The one in use is neither removed nor made less than it
 * is, and neither is the last administrator.
 */
function actions(account, accounts, own) {
    const kept = account.name === own || account.admin && accounts.filter(one => one.admin && !one.locked).length <= 1;
    return [
        ...(kept ? [] : [{ id: "remove", name: "Remove..." }]),
        ...(account.admin ? (kept ? [] : [{ id: "standard", name: "No administrator..." }]) : [{ id: "admin", name: "Administrator..." }]),
        { id: "rename", name: "Full name..." },
        { id: "password", name: "Password..." }
    ];
}

/** Returns why this cannot be the name of a new account, or an empty text. */
function wrongName(name, accounts) {
    return !/^[a-z_][a-z0-9_-]{0,30}$/.test(name) ? "A name has small letters, digits, - and _, and begins with a letter."
        : accounts.some(one => one.name === name) ? "There is an account with that name." : "";
}

/** Returns why this cannot be a full name, or an empty text. It may be left out. */
function wrongReal(real) {
    return /[\x00-\x1f\x7f-\x9f\u2028\u2029]/.test(real) ? "A full name is one line of letters and signs."
        : /[:,]/.test(real) ? "A full name has no colon and no comma." : real.length > 100 ? "That is too long." : "";
}

/** Returns a name to log in with for somebody's full name: the first name, with a number where it is taken. */
function nameFor(real, accounts) {
    const first = real.trim().split(/\s+/)[0].normalize("NFD").toLowerCase().replace(/[^a-z0-9_-]/g, "").replace(/^[^a-z]+/, "").slice(0, 28);
    if (first === "")
        return "";
    let name = first;
    for (let count = 2; wrongName(name, accounts) !== ""; count++)
        name = first + count;
    return name;
}

// Whoever is in one of these can become an administrator with it: those in "input" can read every key that is typed.
const strong = ["disk", "docker", "dockerroot", "incus-admin", "input", "kmem", "libvirt", "lxd", "mem", "mock", "shadow"];

/**
 * Returns the groups that a person can be put in, each with a \c name and whether it is
 * \c strong, from \a groups and \a accounts, what getent says of both. Left out are those
 * that belong to one account, those that make an administrator, which is asked for by itself,
 * and empower, whose members polkit never asks for a password.
 */
function groups(groups, accounts) {
    const names = text => text.split("\n").map(line => line.split(":")[0]).filter(name => name !== "");
    const own = new Set(names(accounts).concat("root", "wheel", "sudo", "empower"));
    return [...new Set(names(groups))].filter(name => !own.has(name) && /^[A-Za-z_][A-Za-z0-9_-]{0,31}$/.test(name)).sort()
        .map(name => ({ name: name, strong: strong.includes(name) }));
}

/** Whether \a text can be a new password: 8 letters or more, and no longer than the system stores. */
function fits(text) {
    return text.length >= 8 && !/[\x00-\x1f\x7f]/.test(text) && encodeURIComponent(text).replace(/%../g, "x").length <= 256;
}
