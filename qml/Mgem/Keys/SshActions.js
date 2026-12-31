// SPDX-License-Identifier: GPL-3.0-or-later
// What the Keys window says of the things that can be done with an SSH key, in the form that KeyActions.js has them.
.pragma library
.import "KeyRules.js" as Rules

/** Returns what this computer knows of the places that have a key, and that it does not know them all. */
function places(key) {
    return [
        key.hosts.length ? Rules.fill(qsTr("The settings of SSH use this key for: %1."),
            key.hosts.map(Rules.brief).join(", ")) : "",
        key.admitted ? qsTr("It may log in to this account.") : "",
        key.hosts.length || key.admitted
            ? qsTr("Other places that have it are not known here, such as servers and sites where it was pasted.")
            : qsTr("This computer does not know which places have it, such as servers and sites where it was pasted.")
    ].filter(part => part).join(" ");
}

// Those with "steps" have pages of their own, in SshSteps.qml.
const all = {
    put: {
        name: qsTr("Put on a computer..."),
        says: () => qsTr("Adds the public part to the keys that may log in to an account on another computer, and " +
            "tries the login."),
        steps: true
    },
    use: {
        name: qsTr("Use for a computer..."),
        says: () => qsTr("Gives a computer a name. Programs that use SSH reach it by that, and log in with this key."),
        steps: true
    },
    rename: {
        name: qsTr("Rename..."),
        says: () => qsTr("Gives the files of the key another name, also where the settings of SSH name them."),
        steps: true
    },
    copy: {
        name: qsTr("Copy the public part"),
        says: () => qsTr("Puts the public part on the clipboard, for the computer or the site that you want to log " +
            "in to. There is nothing secret in it."),
        done: () => qsTr("The public part is on the clipboard for as long as this window is open. Paste it where a " +
            "public key is asked for.")
    },
    export: {
        name: qsTr("Save the public part"),
        says: () => qsTr("Writes a file for the computers that you want to log in to. There is nothing secret in it."),
        file: true,
        done: () => qsTr("The public part is saved. A computer lets you in with the key once this line is among the " +
            "keys of your account there.")
    },
    load: {
        name: qsTr("Give it to ssh-agent"),
        says: () => qsTr("You type the password now, and ssh does not ask for it again until you log out or take the " +
            "key out. The agent of gpg is another matter: it asks for a password of its own, and keeps the key until " +
            "its line in ~/.gnupg/sshcontrol is taken away."),
        done: () => qsTr("ssh-agent has the key. Programs of yours can log in with it without a password for as long " +
            "as it is there.")
    },
    unload: {
        name: qsTr("Take it out of ssh-agent"),
        says: key => key.secret === "here"
            ? qsTr("The key stays in its file. The next time that it is used, its password is asked for.")
            : qsTr("No file here has its secret part, so ssh-agent may have the last copy of the key."),
        asks: key => key.secret === "here" ? "" : Rules.fill(qsTr("Take %1 out of ssh-agent?\n\nNo file here has its " +
            "secret part, so this may be the last copy of the key. It cannot be had back from the agent."),
            Rules.wholeName(key)),
        agrees: qsTr("Take it out"),
        done: () => qsTr("ssh-agent does not have the key any more.")
    },
    remake: {
        name: qsTr("Renew"),
        says: () => qsTr("An SSH key does not end, so this makes a new one beside it. Do so when somebody may have " +
            "got hold of the old one, or when its kind is weak. The old one stays until you delete it."),
        asks: key => Rules.fill(qsTr("Make a new key to take the place of %1?\n\n%2\n\nEach place needs the public " +
            "part of the new key before you can log in there with it."), Rules.wholeName(key), places(key)),
        agrees: qsTr("Make it"),
        done: key => qsTr("The new key is made. Give its public part to each place that has the old one, and try it. " +
            "Then take the old one away there, and delete it here.") + " " + places(key)
    },
    password: {
        name: qsTr("Change the password"),
        says: key => key.locked ? qsTr("Asks for the old password and then for a new one. The key stays the same, " +
            "and nothing changes where you log in with it.")
            : qsTr("Asks for a password for the key, which has none. The key stays the same, and nothing changes " +
                "where you log in with it."),
        offered: qsTr("The key that was taken in has no password, so whoever gets the file can use it. " +
            "Give it one now?"),
        done: () => qsTr("The key has the new password. A backup from before is still as it was: make a new one, and " +
            "delete the old.")
    },
    backup: {
        name: qsTr("Save a backup"),
        says: () => qsTr("Writes the secret part to a file, locked with the password of the key. With it the key can " +
            "be had back when this computer is lost."),
        asks: key => Rules.fill(qsTr("Save the secret part of %1 to a file?\n\nWhoever has the file and the password " +
            "can log in as you. Keep it on a stick or a disk in a safe place, not in a mail or a shared folder."),
            Rules.wholeName(key)),
        agrees: qsTr("Choose a place..."),
        offered: qsTr("The key is made. Save a backup now? Without one, the key is lost with this computer, and you " +
            "need another way to log in where it is used.\n\nThe file is locked with the password of the key. Keep " +
            "it in a safe place, away from this computer."),
        file: true,
        done: () => qsTr("The backup is saved, locked with the password of the key. Put it in a safe place, away " +
            "from this computer.")
    },
    delete: {
        name: qsTr("Delete"),
        says: key => !key.own ? qsTr("Takes the public part away from this computer.")
            : key.linked ? qsTr("Takes away the link to the key. The file that it leads to stays.")
            : qsTr("Takes the key away from this computer, its secret part too. Without a backup you cannot log in " +
                "with it any more."),
        done: () => qsTr("The key is deleted. The places where it was used still let it in: take it away there too."),
        doneKept: {
            link: qsTr("The link is deleted. The key is still in the file that it led to."),
            agent: qsTr("The files are deleted, but ssh-agent still has the key and can log in with it. That of gpg " +
                "keeps it until its line in ~/.gnupg/sshcontrol is taken away."),
            unsure: qsTr("The files are deleted. Whether ssh-agent still has the key cannot be told: ssh-add -l " +
                "lists what it has.")
        }
    }
};

const free = {
    admit: {
        name: qsTr("May log in here..."),
        says: qsTr("Shows whose keys may log in to your account on this computer. You can add some and take them " +
            "away."),
        button: qsTr("Go on...")
    },
    make: {
        name: qsTr("Make an SSH key..."),
        says: qsTr("A key for logging in to other computers and sites, with a password of your own. It does not end.")
    },
    look: {
        name: qsTr("Take in an SSH key from a file..."),
        says: qsTr("Shows the secret key in a file, such as a backup of yours. Nothing is taken in before you say so."),
        button: qsTr("Choose a file..."),
        title: qsTr("File with a secret key"),
        taken: qsTr("The key is taken in, with its public part. It has the password that it had."),
        takenOpen: qsTr("The key is taken in, with its public part. It has no password, so whoever gets the file can " +
            "use it.")
    }
};

/** Returns what is lost when a key is deleted, where `keys` are all that are here. */
function losing(key, keys) {
    const same = keys.filter(one => key.shared.includes(one.id)).map(one => Rules.brief(one.file));
    return [
        !key.own ? qsTr("Only this public part is deleted.")
            : key.linked ? qsTr("Its file is a link. Only the link is deleted, and the key stays where it leads.")
            : qsTr("Its secret part is deleted too. Where only this key lets you in, you cannot log in any more, " +
                "unless you have a backup."),
        key.links.length ? Rules.fill(qsTr("These links lead to it, and will lead nowhere: %1."),
            key.links.map(Rules.brief).join(", ")) : "",
        key.own && !key.fingerprint ? qsTr("Its file does not say which key it is.") : "",
        same.length ? Rules.fill(qsTr("The same key is also in %1, which stays."), same.join(", ")) : "",
        key.also?.length ? Rules.fill(qsTr("Its public part is also in %1, which stays."),
            key.also.map(Rules.brief).join(", ")) : "",
        key.own ? places(key) : ""
    ].filter(part => part).join(" ");
}
