// SPDX-License-Identifier: GPL-3.0-or-later
// What the Keys window says of the things that can be done, by the words that the scripts have for them.
.pragma library
.import "KeyRules.js" as Rules
.import "SshActions.js" as Ssh

// Each has its name, what it does and what comes after it. "asks" is what is asked before it is done, with the text of
// the button that agrees, and "file" says that it needs a place for a file. "offered" is what is said when it is
// offered after a key was made. These are for GPG keys, and SshActions.js has those for SSH.
const all = {
    renew: {
        name: qsTr("Renew"),
        says: () => qsTr("The key holds for two years from today, with its parts. It stays the same key, and nothing " +
            "that was encrypted to it is lost."),
        done: () => qsTr("The key is renewed. Those who have it still see the old end: send it to the key server " +
            "again, or save the public part and give them that.")
    },
    send: {
        name: qsTr("Send to a key server"),
        says: server => qsTr("Puts the public part on %1, where others find it.").arg(server),
        asks: (key, server) => Rules.fill(qsTr("Send the public part of %1 to %2?\n\nEveryone can read it there, " +
            "with the name and the address. It cannot be taken back: what was sent once can be copied by anyone and " +
            "stays."),
            Rules.wholeName(key), server),
        agrees: qsTr("Send"),
        done: () => qsTr("The key was sent. Tell others its fingerprint, so that they can compare it. Some servers " +
            "show the address only after you have confirmed it on their page.")
    },
    trust: {
        name: qsTr("Trust"),
        says: () => qsTr("Says on this computer that the key belongs to the person it names. Compare the fingerprint " +
            "with them first, by telephone or face to face."),
        asks: key => Rules.fill(qsTr("Ask the owner to read out the fingerprint of the key, by telephone or face to " +
            "face, and not by mail. Is it this one, and are all of its names theirs?\n\n%1\n\n%2"),
            Rules.toCompare(key), Rules.allNames(key)),
        agrees: qsTr("It is the same"),
        done: () => qsTr("The key is trusted. What is signed with it is now shown as theirs, and you can encrypt to " +
            "it. This is known on this computer only.")
    },
    own: {
        name: qsTr("This key is mine"),
        says: () => qsTr("A key that came from a file or another computer does not count as yours before you say so. " +
            "Then you can renew it, save it and trust the keys of others with it."),
        asks: (key, server, keys) => {
            const same = Rules.sameName(key, keys);
            return Rules.fill(qsTr("Is this key yours, made by you or from a backup of yours?\n\n%1\n%2\n\n"),
                Rules.wholeName(key), Rules.toCompare(key))
                + (key.shared.length ? Rules.fill(qsTr("A secret part of it is also used for %1. Anybody can put " +
                    "such a part under a key of their own, so this key %2. If you say that it is, a new password " +
                    "for it is also the new one there, and the keys that it has signed are trusted.\n\n"),
                    otherUses(key, keys), key.shared.every(use => ["ssh", "mail"].includes(use))
                        ? qsTr("may not be yours") : qsTr("is most likely not yours")) : "")
                + qsTr("Whoever has it decides which keys are trusted here. Say no to a key that somebody gave you.")
                + (key.secret === "part" ? "\n\n" + qsTr("Not all of its secret part is here.") : "")
                + (same.length ? "\n\n" + Rules.fill(qsTr("You have another key by that name, so this one may be " +
                    "made to look like it:\n%1"), same.map(Rules.toCompare).join("\n\n")) : "");
        },
        agrees: qsTr("It is mine"),
        done: () => qsTr("The key is known as yours.")
    },
    export: {
        name: qsTr("Save the public part"),
        says: () => qsTr("Writes a file for others, who need it to write to you and to check what you signed. There " +
            "is nothing secret in it."),
        file: true,
        done: () => qsTr("The public part is saved. Give the file to others, and tell them the fingerprint in " +
            "another way, so that they can compare it.")
    },
    password: {
        name: qsTr("Change the password"),
        says: (key, keys) => qsTr("Asks for the old password and then for a new one. The key stays the same, and " +
            "nobody else has to know.") + (key.shared.length
            ? " " + Rules.fill(qsTr("It is then also the new one for %1."), otherUses(key, keys)) : ""),
        done: () => qsTr("The password is changed. A backup from before still has the old one: make a new backup, " +
            "and delete the old.")
    },
    backup: {
        name: qsTr("Save a backup"),
        says: () => qsTr("Writes the secret part to a file, locked with the password of the key. With it the key can " +
            "be had back when this computer is lost."),
        asks: key => Rules.fill(qsTr("Save the secret part of %1 to a file?\n\nWhoever has the file and the password " +
            "can read what was written to you and sign as you. Keep it on a stick or a disk in a safe place, not in " +
            "a mail or a shared folder."), Rules.wholeName(key)),
        agrees: qsTr("Choose a place..."),
        offered: qsTr("The key is made. Save a backup now? Without one, the key is lost with this computer, and with " +
            "it all that was encrypted to it.\n\nThe file is locked with the password of the key. Keep it in a safe " +
            "place, away from this computer."),
        file: true,
        done: () => qsTr("The backup is saved, locked with the password of the key. Put it in a safe place, away " +
            "from this computer.")
    },
    revocation: {
        name: qsTr("Save the certificate that takes it back"),
        says: () => qsTr("Writes a file by which the key can be declared invalid when it is stolen or its password " +
            "forgotten. Keep it apart from the backup."),
        offered: qsTr("Save the certificate that takes the key back? With it you can declare the key invalid when it " +
            "is stolen or you forget the password. Keep it apart from the backup."),
        file: true,
        done: () => qsTr("The certificate is saved. Whoever has it can make your key invalid, so keep it safe. The " +
            "file says how it is used.")
    },
    delete: {
        name: qsTr("Delete"),
        says: key => key.own ? qsTr("Takes the key away from this computer, its secret part too. What was encrypted " +
            "to it cannot be read any more without a backup.")
            : Rules.isUnsaid(key) ? qsTr("Takes the public part of the key away from this computer.")
            : qsTr("Takes the key away from this computer. It can be taken in again from a file or a key server."),
        done: () => qsTr("The key is deleted."),
        doneKept: qsTr("The key is deleted. A secret part of it is still here.")
    }
};

// What can be done without a key, by the kind of key and the word that its script has, in the order that is shown.
// "taken" is said when a key was taken in with its secret part.
const free = {
    "ssh:admit": Ssh.free.admit,
    "ssh:make": Ssh.free.make,
    "gpg:make": {
        name: qsTr("Make a GPG key..."),
        says: qsTr("A key for signing and for encrypting, with a password of your own. It holds for two years and " +
            "can be renewed.")
    },
    "ssh:look": Ssh.free.look,
    "gpg:look": {
        name: qsTr("Take in GPG keys from a file..."),
        says: qsTr("Shows what is in a file with keys, such as one that somebody sent you or a backup. Nothing is " +
            "taken in before you say so."),
        button: qsTr("Choose a file..."),
        title: qsTr("File with keys"),
        taken: qsTr("It is taken in, with the secret part. It does not count as yours before you say so with \"This " +
            "key is mine\".")
    },
    "gpg:find": {
        name: qsTr("Look for a GPG key at a server..."),
        says: qsTr("Asks a key server for the key of somebody else.")
    }
};

/** Returns what there is to say of an action with a key, or undefined when nothing is known of it. */
function about(action, key) {
    return key.kind === "ssh" ? Ssh.all[action] : all[action];
}

/** Returns the things that can be done with a key and are said something of, in the order of its script. */
function possible(key) {
    return key.actions.filter(action => about(action, key));
}

/** Returns what is said when an action was done with a key, where `stays` says that its secret part is still here,
    or where. */
function outcome(action, key, stays) {
    const one = about(action, key);
    return !stays ? one.done(key) : typeof stays === "string" ? one.doneKept[stays] : one.doneKept;
}

/** Returns what else uses secret parts of a key, as a part of a sentence. `keys` are all that are here. Not more than
    two of them are named, first those that are one's own where this one is not, and the other way round. */
function otherUses(key, keys) {
    const others = key.shared.map(id => keys.find(one => one.id === id)).filter(one => one)
        .sort((one, two) => (one.own === key.own) - (two.own === key.own));
    const uses = others.slice(0, 2).map(one => Rules.fill(one.own ? qsTr("your key %1 (%2)")
        : qsTr("the key %1 (not said to be yours, %2)"), Rules.wholeName(one), Rules.shown(one.fingerprint)));
    if (others.length > 2)
        uses.push(qsTr("%1 more keys").arg(others.length - 2));
    if (key.shared.includes("ssh"))
        uses.push(qsTr("logging in with SSH"));
    if (key.shared.includes("mail"))
        uses.push(qsTr("a certificate for mail (S/MIME)"));
    return uses.join(qsTr(" and "));
}

/** Returns what stays of a key of one's own when it is deleted, or an empty text. */
function staying(key, keys) {
    if (!key.shared.length)
        return "";
    const unsaid = keys.filter(one => !one.own && key.shared.includes(one.id)).map(one => one.id);
    return " " + Rules.fill(qsTr("What is also used for %1 stays."), otherUses(key, keys)) + (!unsaid.length ? ""
        : " " + (key.shared.every(use => unsaid.includes(use))
            ? qsTr("Delete what is not said to be yours first, and nothing of this key stays.")
            : qsTr("Delete what is not said to be yours first, and nothing stays for that.")));
}

/** Returns what is said of an action with a key, where `server` is the name of the key server and `keys` are all that
    are here. */
function sentence(action, key, server, keys) {
    return action === "send" ? all.send.says(server) : about(action, key).says(key, keys);
}

/** Returns what is asked before an action, or an empty text when nothing is. `keys` are all that are here. */
function question(action, key, server, keys) {
    return about(action, key).asks?.(key, server, keys) ?? "";
}

/** Returns the question before a key is deleted, where `ending` says when it ends and `keys` are all that are here. Its
    name is to be typed. */
function deleting(key, ending, keys) {
    const digits = key.end, name = Rules.shown(key.typed);
    const lost = key.kind === "ssh" ? Ssh.losing(key, keys)
        : key.own ? qsTr("Its secret part is deleted too. What was encrypted to it can never be read again, " +
            "unless you have a backup.")
            + staying(key, keys)
        : Rules.isUnsaid(key) && key.shared.length ? Rules.fill(qsTr("A secret part of it is here, and stays. It is " +
            "also used for %1."), otherUses(key, keys))
        : Rules.isUnsaid(key) ? qsTr("A secret part is here, and stays, as you have not said that the key is yours. " +
            "If it is, say so first: then that part is deleted too.")
        : qsTr("What it signed can no longer be checked here.");
    const asked = name === digits || digits === "" ? qsTr("Type \"%5\" to delete it:")
        : qsTr("Type \"%5\" to delete it, or the end of the fingerprint, %6:");
    return Rules.fill(qsTr("Delete the key %1?\n%2.\n%3\n\n%4") + "\n\n" + asked, Rules.wholeName(key), ending,
        Rules.toCompare(key), lost, name, digits);
}
