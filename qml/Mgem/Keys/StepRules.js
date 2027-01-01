// SPDX-License-Identifier: GPL-3.0-or-later
// What is said while something is done on another computer, and while a key is used for one or renamed.
.pragma library
.import "KeyRules.js" as Rules

/** Returns where a computer is reached, from its account, address and port. */
function where(computer) {
    const port = !computer.port || computer.port === "22" ? ""
        : Rules.fill(qsTr(", port %1"), Rules.shown(computer.port));
    return Rules.fill(qsTr("%1 at %2"), Rules.brief(computer.account), Rules.brief(computer.address)) + port;
}

/** Returns the same with the name of the computer before it, where that is another one than the address. */
function whole(name, computer) {
    return name === computer.address ? where(computer) : Rules.brief(name) + ": " + where(computer);
}

/** Returns a name for a computer that was typed by its address, or an empty text when that is only a number. */
function proposed(address) {
    return /^[a-z][^:]*$/i.test(address) ? address.split(".")[0] : "";
}

const back = { id: "back", name: qsTr("Back") };
const again = { id: "again", name: qsTr("Try again"), primary: true };
const use = { id: "use", name: qsTr("Use for this computer...") };
const done = { id: "done", name: qsTr("Done"), primary: true };

// By the states of mgem-put-key, for a key: what it means, more words, and the buttons where they are others than
// "Back" and "Try again". %1 is the name of the computer, %2 its port and %3 what was said here. Words that end with a
// colon are followed by what ssh said, or that computer. That is not to pass for words of ours, so it is shown apart.
const outcomes = {
    there: [qsTr("The key is there already."), qsTr("%1 lets you in with it. Nothing was changed."), [use, done]],
    done: [qsTr("%1 lets you in with this key."), qsTr("The login was tried just now."), [use, done]],
    password: [qsTr("That was not the password."), qsTr("Nothing was put on %1.")],
    unlocked: [qsTr("The key is there, but the login was not tried."), qsTr("That was not the password of the key.")],
    closed: [qsTr("The key is there, but the login was not tried."), qsTr("The password of the key was not given.")],
    cancelled: [qsTr("No password was given."), qsTr("Nothing was put on %1.")],
    prompt: [qsTr("The window that asks for passwords cannot be shown."),
        qsTr("Install pinentry-qt, and begin a new session.")],
    odd: [qsTr("%1 asks for something else than the password."),
        qsTr("Only the password is given from here, so nothing was put there. It says:")],
    keysonly: [qsTr("%1 takes no passwords."), qsTr("The key cannot be put there from here. Save its public part and " +
        "give it to someone who can log in there. In MGEM there, it is added under \"May log in here\"."),
        [back, { id: "export", name: qsTr("Save the public part..."), primary: true }]],
    nokeys: [qsTr("%1 takes no keys."), qsTr("Whoever looks after it can allow them. Nothing was put there.")],
    ended: [qsTr("%1 took the key, and ended the login with an error."), qsTr("It may let nobody run programs there, " +
        "as a site for git or a place for files does. The key works for what it does allow."), [use, done]],
    untrusted: [qsTr("The fingerprint of %1 is not taken."),
        qsTr("Nothing was sent. ssh or that computer says:"), [Object.assign({ primary: true }, back)]],
    unsure: [qsTr("The fingerprint of %1 cannot be looked at here."), qsTr("%3\n\nNothing was sent."),
        [Object.assign({ primary: true }, back)]],
    unkept: [qsTr("The file with the fingerprints was not changed."), qsTr("%3\n\nNothing was sent.")],
    cutoff: [qsTr("%1 answers, but no login could be tried."), qsTr("ssh or that computer says:")],
    refused: [qsTr("The key is there, but did not log you in."),
        qsTr("%1 may not take keys for this account, or others there may write in its folder.")],
    unreached: [qsTr("%1 does not answer."),
        qsTr("See that it is on, that it is on your network, and that it takes SSH at port %2.")],
    heldoff: [qsTr("%1 takes no more tries for now."),
        qsTr("There were too many that did not log in. Wait a minute, and try again.")],
    failed: [qsTr("The key could not be put on %1."), qsTr("ssh or that computer says:")],
    settings: [qsTr("ssh does not take its settings."), "%3"],
    broken: [qsTr("The program that puts keys on other computers has ended."),
        qsTr("It is mgem-put-key, in the package mgem-helpers."), [back]]
};

/** Returns fingerprints, each on a line, with the kinds of the keys that they are of where these differ. */
function prints(ones, others) {
    const mixed = new Set([...ones, ...others].map(one => one.kind)).size > 1;
    return ones.map(one => mixed ? one.kind + " " + one.print : one.print).join("\n");
}

/** Returns the title, the words, what is quoted below them and the buttons for what the work on a computer has come to,
    and whether it is wrong.
    What is done there can have its own table of outcomes, for the states where it has others than a key. */
function outcome(told, name, own) {
    if (told.state === "changed")
        return { wrong: true, title: Rules.fill(qsTr("%1 has another fingerprint."), Rules.brief(name)),
            words: Rules.fill(qsTr("It was set up anew, or another computer answers in its place. Nothing was " +
                "sent.\n\n%1Shown now:\n%2\n\n%3"), told.kept ? Rules.fill(qsTr("Kept here:\n%1\n"),
                prints(told.kept, [told.shown])) : "", prints([told.shown], told.kept ?? []),
                told.forgets ? qsTr("Forget the old one only if you know why it changed.")
                    : qsTr("The old one is not in a file of yours, so it is not forgotten here.")),
            actions: [...told.forgets ? [{ id: "forget", name: qsTr("Forget the old one...") }] : [],
                Object.assign({ primary: true }, back)] };
    const [title, words, actions] = own?.[told.state] ?? outcomes[told.state] ?? own?.failed ?? outcomes.failed;
    const said = (told.text ?? "").split("\n").map(Rules.shown).join("\n");
    const filled = text => Rules.fill(text, Rules.brief(name), Rules.shown(told.port) || "22", said);
    const all = words + (told.state === "unreached" && told.text ? "\n\n" + qsTr("ssh or that computer says:") : "");
    return { wrong: !["there", "done", "ended", "asked"].includes(told.state), title: filled(title),
        words: filled(all), quoted: all.endsWith(":") ? said : "", actions: actions ?? [back, again] };
}

/** Returns what ComputerSteps says while a key is put on a computer. */
function putting(key) {
    return {
        lines: [{ name: qsTr("Key"), detail: Rules.wholeName(key) }],
        choose: qsTr("The key is added there, so that it logs you in. The password of the account is needed once."),
        working: () => ({ title: qsTr("Putting the key there..."),
            words: qsTr("Then the login is tried with this key. A window may ask for the password of the key.") }),
        outcome: outcome,
        stopped: (stage, name) => Rules.fill(qsTr("Stopped. The key may be on %1 by now."), Rules.brief(name))
    };
}

/** Returns the question before the fingerprint of a computer is trusted. */
function meeting(told, name) {
    return Rules.fill(qsTr("This computer has not met %1 before. It shows this fingerprint:\n\n%2\n%3\n\nCompare it " +
        "with the one that %1 or its keeper gives. If they differ, another computer is answering."),
        Rules.brief(name), told.shown.kind, told.shown.print);
}

/** Returns the question before a fingerprint is forgotten. */
function forgetting(told, name) {
    return Rules.fill(qsTr("Forget the fingerprint that is kept for %1?\n\n%2\n\nBy it this computer knows that no " +
        "other one answers in its place. The new one is shown next, to be compared."), Rules.brief(name),
        prints(told.kept, []));
}

/** Returns what is said once a key is used for a computer that was \a typed, where \a but is what ssh does otherwise,
    as ssh.py answers it. */
function used(typed, but) {
    const names = { address: qsTr("the address %1"), account: qsTr("the account %1"), port: qsTr("the port %1"),
        key: qsTr("another key") };
    const others = Object.keys(names).filter(what => what in but)
        .map(what => Rules.fill(names[what], Rules.brief(but[what])));
    return "said" in but ? Rules.fill(qsTr("%1 is written down, but ssh does not take its settings. It says: %2"),
            Rules.brief(typed.name), Rules.shown(but.said))
        : others.length > 0 ? Rules.fill(qsTr("%1 is written down, but something else in the settings of SSH comes " +
            "before it. ssh uses %2."), Rules.brief(typed.name), others.join(", "))
        : Rules.fill(qsTr("Programs that use SSH now reach %1 by the name %2, with this key."), where(typed),
            typed.name);
}

/** Returns numbers as a part of a sentence. */
function listed(numbers) {
    return numbers.length === 1 ? Rules.fill(qsTr("line %1 changes"), numbers[0])
        : Rules.fill(qsTr("lines %1 and %2 change"), numbers.slice(0, -1).join(", "), numbers[numbers.length - 1]);
}

/** Returns the question before a key is renamed, from what ssh.py answers for "renaming". */
function renaming(answer) {
    const names = answer.moves.map(([old]) => old), others = answer.moves.map(([_, next]) => next);
    return [Rules.fill(qsTr("Rename %1 to %2?"), names.map(Rules.brief).join(qsTr(" and ")),
        others.map(Rules.brief).join(qsTr(" and "))),
        ...answer.lines.map(line => Rules.fill(qsTr("In %1, %2 from\n  %3\nto\n  %4"), Rules.brief(line.file),
            listed(line.numbers), line.was, line.becomes)),
        answer.doubtful.length === 0 ? "" : qsTr("These lines may name the key too, as ssh fills in a part of them. " +
            "They stay as they are:") + answer.doubtful.map(line => "\n  " + Rules.fill(qsTr("%1, line %2: %3"),
            Rules.brief(line.file), line.number, line.line)).join(""),
        answer.usual ? Rules.fill(qsTr("ssh tries a key by the name %1 without being told of it, and one by the name " +
            "%2 only where its settings name it."), Rules.brief(names[0]), Rules.brief(others[0])) : ""]
        .filter(part => part !== "").join("\n\n");
}
