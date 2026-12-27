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
 * Returns the actions for an account. The one in use is neither removed nor made less than it
 * is, and neither is the last administrator.
 */
function actions(account, accounts, own) {
    const kept = account.name === own || account.admin && accounts.filter(one => one.admin && !one.locked).length <= 1;
    return [
        ...(kept ? [] : [{ id: "remove", name: "Remove..." }]),
        ...(account.admin ? (kept ? [] : [{ id: "standard", name: "No administrator..." }]) : [{ id: "admin", name: "Administrator..." }]),
        { id: "password", name: "Password..." }
    ];
}

/** Returns why this cannot be the name of a new account, or an empty text. */
function wrongName(name, accounts) {
    return !/^[a-z_][a-z0-9_-]{0,30}$/.test(name) ? "A name has small letters, digits, - and _, and begins with a letter."
        : accounts.some(one => one.name === name) ? "There is an account with that name." : "";
}

/** Whether \a text can be a new password: 8 letters or more, and no longer than the system stores. */
function fits(text) {
    return text.length >= 8 && !/[\x00-\x1f\x7f]/.test(text) && encodeURIComponent(text).replace(/%../g, "x").length <= 256;
}
