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
        shell: String(properties.Shell ?? "") || "/bin/sh",
        // 1 is for one that is to be chosen at the next login, and 2 for none.
        password: Number(properties.PasswordMode ?? 0),
        lastLogin: Number(properties.LoginTime ?? 0),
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

/** Returns the accounts in the order of their names, the one in use first. */
function sorted(accounts, own) {
    return accounts.slice().sort((a, b) => (b.name === own) - (a.name === own) || (a.name < b.name ? -1 : 1));
}

/** Returns the groups that give power over the computer, from what "mgem-service groups" says. */
function powers(said) {
    const [closed, strong] = said.split("\n").map(line => line.split(" ").filter(name => name !== ""));
    return { closed: closed, strong: strong ?? [] };
}

/** Returns why this cannot be the name of a new account, or an empty text. The \a powers are those of \l powers. */
function wrongName(name, accounts, powers) {
    return !/^[a-z_][a-z0-9_-]{0,30}$/.test(name) ? "A name has small letters, digits, - and _, and begins with a letter."
        : accounts.some(one => one.name === name) ? "There is an account with that name."
        : powers.closed.concat(powers.strong).includes(name) ? "That name is kept for a group of the system." : "";
}

/** Returns why this cannot be a full name, or an empty text. It may be left out. */
function wrongReal(real) {
    return /[\x00-\x1f\x7f-\x9f\u2028\u2029]/.test(real) ? "A full name is one line of letters and signs."
        : /[:,]/.test(real) ? "A full name has no colon and no comma." : real.length > 100 ? "That is too long." : "";
}

/** Returns a name to log in with for somebody's full name: the first name, with a number where it is taken. */
function nameFor(real, accounts, powers) {
    const first = real.trim().split(/\s+/)[0].normalize("NFD").toLowerCase().replace(/[^a-z0-9_-]/g, "").replace(/^[^a-z]+/, "").slice(0, 28);
    if (first === "")
        return "";
    let name = first;
    for (let count = 2; wrongName(name, accounts, powers) !== ""; count++)
        name = first + count;
    return name;
}

/**
 * Returns the groups that a person can be put in, each with a \c name, its \c members and whether it is
 * \c strong, from \a groups and \a accounts, what getent says of both, and \a powers, as \l powers returns them. Left
 * out are those that belong to one account and those that mgem-service puts nobody in.
 */
function groups(groups, accounts, powers) {
    const names = text => text.split("\n").map(line => line.split(":")[0]).filter(name => name !== "");
    const own = new Set(names(accounts).concat(powers.closed));
    const members = name => groups.split("\n").map(line => line.split(":")).filter(parts => parts[0] === name)
        .map(parts => parts[3] ?? "").join(",").split(",").filter((member, at, all) => member !== "" && all.indexOf(member) === at);
    return [...new Set(names(groups))].filter(name => !own.has(name) && /^[A-Za-z_][A-Za-z0-9_-]{0,31}$/.test(name)).sort()
        .map(name => ({ name: name, strong: powers.strong.includes(name), members: members(name) }));
}

// What each group is for, as far as it is known.
const uses = {
    adm: "Reads some of the logs", audio: "Sound devices", cdrom: "CD and DVD drives", dialout: "Serial ports, boards", disk: "All drives, as root",
    docker: "Containers, as root", dockerroot: "Containers, as root", floppy: "Floppy drives", games: "Scores of games",
    "incus-admin": "Containers, as root", input: "Reads all typing", kmem: "Memory of the kernel", kvm: "Virtual machines' speed",
    libvirt: "Runs virtual machines", lp: "Printers", lxd: "Containers, as root", mem: "Memory of the kernel", mock: "Builds packages, as root",
    printadmin: "Looks after printers", render: "Graphics card", shadow: "Reads stored passwords", "systemd-journal": "Reads the logs",
    tape: "Tape drives", tss: "The security chip", tty: "Writes to terminals", vboxusers: "USB in VirtualBox", video: "Cameras, screens",
    wireshark: "Captures network"
};

/**
 * Returns the groups to mark some of, in the form that PickList has them, with a key before those that are like an
 * administrator. The \a marks are the names of those that are marked.
 */
function groupItems(groups, marks) {
    return groups.map(group => ({ name: group.name, value: group.name, detail: uses[group.name] ?? "", marked: marks.includes(group.name),
        bold: marks.includes(group.name), icon: group.strong ? "mgem-key-symbolic" : "" }));
}

/** Returns what is said of one of the \a groups by its \a name. */
function groupWords(groups, name) {
    const group = groups.find(one => one.name === name);
    return !group ? "" : (uses[name] ? uses[name] + ". " : "") + (group.strong ? "Whoever is in it can become an administrator. " : "")
        + "Return or Space marks a group.";
}

/** Returns what mgem-service is to do so that an account that was in the groups \a before is in \a marks: no other is named. */
function groupChanges(before, marks) {
    return marks.filter(name => !before.includes(name)).concat(before.filter(name => !marks.includes(name)).map(name => "-" + name));
}

// Why passwd did not take a new password.
const refusals = {
    used: "You have had it before.", same: "It is too much like the present one.", name: "It has your name in it.",
    short: "It is too short.", word: "It is a common word, or close to one.", regular: "It is too simple or too regular.",
    kinds: "It needs more kinds of signs, such as capitals or digits.", signs: "It is too long, or has signs that cannot be typed at a login."
};

/** Returns why a change of one's own password led to nothing, from what mgem-password \a said, or an empty text. */
function passwordTrouble(said) {
    const detail = said.detail === "" ? "" : " The system says: " + said.detail;
    switch (said.trouble) {
    case "present":
        // passwd says the same of an account that has ended.
        return "That password was not taken. Type the one that you have now.";
    case "differ":
        return "They were not the same. Type the new password again.";
    case "refused":
        return "That password is not taken. " + (said.reason === "short" && said.least > 0 ? `It needs ${said.least} letters or more.`
            : refusals[said.reason] ?? "Choose another." + detail);
    case "early":
        return "Your password was changed too lately to be changed again now.";
    case "unable":
        return "Your password could not be changed." + detail;
    }
    return "";
}

/** Whether \a text can be a new password: 8 letters or more, and no longer than the system stores. */
function fits(text) {
    return text.length >= 8 && !/[\x00-\x1f\x7f]/.test(text) && encodeURIComponent(text).replace(/%../g, "x").length <= 256;
}
