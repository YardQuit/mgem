// SPDX-License-Identifier: GPL-3.0-or-later
// What the Keys window and the reminder say of keys, in the shape in which the scripts beside this tell of them.
// keeping.py describes it. Nothing here knows which program looks after a kind of key.
.pragma library
.import Mgem.Files as Files

const day = 86400;
/** How many days before the end of a key it is time to do something. */
const early = 30;

/** Returns in how many days a key ends, less than 0 when it has, or null when it does not. `now` is in seconds. */
function daysLeft(key, now) {
    if (key.ends === null || key.ends === undefined)
        return null;
    return key.ends < now ? -Math.ceil((now - key.ends) / day) : Math.floor((key.ends - now) / day);
}

/**
 * Returns the key among `keys` that is the one given, which was read before: the one with its id, or else one with the
 * same fingerprint, as a file of a key can have moved. Undefined when there is none.
 */
function sameKey(key, keys) {
    if (!key)
        return undefined;
    const alike = one => one.kind === key.kind && one.fingerprint === key.fingerprint;
    return keys.find(one => one.id === key.id) ?? (key.fingerprint ? keys.find(alike) : undefined);
}

/** Whether a secret part of a key is here that the person has not said to be theirs. */
function isUnsaid(key) {
    return key.secret !== "none" && !key.own;
}

/** Whether a key can be renewed here. That needs its first part, which some keep elsewhere. */
function isRenewable(key) {
    return key.actions.includes("renew");
}

/** Whether a key of one's own has ended or does so soon. */
function isPressing(key, now) {
    const left = daysLeft(key, now);
    return key.own && key.state === "good" && left !== null && left < early;
}

/**
 * Returns the keys in the order they are shown: one's own that end soon or have ended, one's own, those
 * that may be, and those of others.
 */
function sorted(keys, now) {
    const place = key => isPressing(key, now) ? 0 : key.own ? 1 : isUnsaid(key) ? 2 : 3;
    return [...keys].sort((a, b) => place(a) - place(b) || (place(a) === 0 ? a.ends - b.ends : 0)
        || nameOf(a).localeCompare(nameOf(b)) || (a.id < b.id ? -1 : 1));
}

/** Returns a text from outside on one line, with a mark for what cannot be seen. */
function shown(text) {
    return Files.Listing.shown(text ?? "");
}

/** Returns a text from outside in a length that leaves room for others, with a mark where its middle is left out. */
function brief(text) {
    const letters = Array.from(shown(text)), most = 60;
    return letters.length <= most ? letters.join("") : letters.slice(0, 35).join("") + "\u2026"
        + letters.slice(1 - most + 35).join("");
}

/** Returns what a button for a folder below ~/.ssh says, short, so that several stand in a row. */
function folderName(folder) {
    const letters = Array.from(shown(folder)), most = 18;
    if (folder === "")
        return "~/.ssh";
    return letters.length <= most ? letters.join("") : "\u2026" + letters.slice(1 - most).join("");
}

/** Returns a text with others in the place of its %1, %2 and so on, whatever stands in those. */
function fill(text, ...others) {
    return text.replace(/%([1-9])/g, (mark, at) => others[at - 1] ?? mark);
}

/** Returns what a key is called. */
function nameOf(key) {
    return brief(key.name) || brief(key.address) || qsTr("Without a name");
}

/** Returns the name of a key with its address, or with its file for one that is a file. */
function wholeName(key) {
    if (key.file)
        return brief(key.file) === nameOf(key) ? nameOf(key) : fill(qsTr("%1 (%2)"), nameOf(key), brief(key.file));
    const address = brief(key.address);
    return address === "" || address === nameOf(key) ? nameOf(key) : nameOf(key) + " <" + address + ">";
}

/** Returns when a key ends, as a sentence without its point. `date` turns seconds into the text of a day. */
function ending(key, now, date) {
    const left = daysLeft(key, now);
    if (left === null)
        return qsTr("Does not end");
    if (left < 0)
        return qsTr("Ended %1").arg(date(key.ends));
    if (left >= early)
        return qsTr("Ends %1").arg(date(key.ends));
    return left === 0 ? qsTr("Ends within a day") : left === 1 ? qsTr("Ends in 1 day")
        : qsTr("Ends in %1 days").arg(left);
}

/** Returns what stands beside a key in the list: its kind, and how it is with it. */
function detail(key, now, date) {
    const word = standing(key, now, date);
    return fill(qsTr("%1, %2"), key.kind.toUpperCase(), word.charAt(0).toLowerCase() + word.slice(1));
}

/** Returns how it is with a key, without its kind. */
function standing(key, now, date) {
    if (key.state !== "good")
        return key.state === "revoked" ? qsTr("Taken back") : qsTr("Cannot be used");
    if (key.kind === "ssh")
        return key.weak ? qsTr("Weak") : key.certificate ? qsTr("Certificate")
            : !key.own ? qsTr("Public part") : qsTr("Yours");
    if (isPressing(key, now) || daysLeft(key, now) < 0)
        return ending(key, now, date);
    return key.own ? qsTr("Yours") : isUnsaid(key) ? qsTr("Yours? Say so")
        : key.trusted ? qsTr("Trusted") : qsTr("Not verified");
}

const uses = { sign: qsTr("signing"), encrypt: qsTr("encrypting"), login: qsTr("logging in"),
    certify: qsTr("vouching for others") };
const secrets = {
    here: qsTr("The secret part is here."), part: qsTr("Not all of the secret part is here."),
    card: qsTr("The secret part is on a card."), none: qsTr("The secret part is not here.")
};

/** Returns the first names a key has beside its own, as a sentence, or an empty text. */
function otherNames(key) {
    const most = 3, others = key.others ?? [], more = Math.max(0, others.length - most) + (key.unnamed ?? 0);
    const names = others.slice(0, most).map(other => key.trusted && !other.trusted
        ? fill(qsTr("%1 (not verified)"), brief(other.name)) : brief(other.name)).join(", ");
    return names === "" ? "" : more > 0 ? fill(qsTr("Also: %1 and %2 more."), names, more)
        : fill(qsTr("Also: %1."), names);
}

/** Returns the names of a key as they are, each on a line. There may be more, which `comparable` says. */
function allNames(key) {
    const name = shown(key.name), address = shown(key.address);
    return [name && address ? name + " <" + address + ">" : name || address,
        ...(key.others ?? []).map(other => shown(other.name))].join("\n");
}

/** Returns what is odd about an SSH key, as sentences, or an empty text. */
function warnings(key) {
    return [
        key.weak ? qsTr("Its kind is weak: make a new one to take its place.") : "",
        key.locked === false ? qsTr("It has no password, so whoever gets the file can use it.") : "",
        key.crowded ? qsTr("Its file has more in it than one key, so it is not changed, saved or deleted here.") : "",
        key.mismatched ? qsTr("The public file beside it is that of another key.") : "",
        key.linked ? qsTr("Its file is a link to another place.") : ""
    ].filter(part => part).join(" ");
}

const sshSecrets = {
    here: qsTr("The secret part is here."), card: qsTr("The secret part is in a security key."),
    none: qsTr("The secret part is not here."), unread: qsTr("The file with the secret part cannot be read."),
    unsure: qsTr("The file beside it may be the secret part, and says so only when its password is changed.")
};

/** Returns what is to be said of a key that ssh does not find by itself, or nothing. */
function unfound(key) {
    return key?.setting ? qsTr("ssh does not find it by itself. For that, ~/.ssh/config needs the line:") + "\n"
        + shown(key.setting) : "";
}

/** Returns what is told of an SSH key that is chosen. */
function sshFacts(key, date) {
    if (key.exposed)
        return qsTr("Others on this computer can read the file of this key, so ssh does not use it.") + "\n"
            + shown(key.fingerprint);
    const found = "known" in key, make = shown(key.make);
    return [
        [make === "" ? "" : key.certificate ? fill(qsTr("Certificate for %1."), make) : make + ".",
            found ? "" : fill(qsTr("The file %1 in ~/.ssh."), brief(key.file))].filter(part => part).join(" "),
        shown(key.fingerprint) || (key.state === "good" ? qsTr("Which key it is shows when it gets a new password or " +
            "is taken in, as its file is of an old form.") : ""),
        [found || key.certificate ? "" : sshSecrets[key.secret] ?? "",
            key.locked ? qsTr("It is locked with a password.") : "",
            key.loaded ? qsTr("ssh-agent has it.") : ""].filter(part => part).join(" "),
        warnings(key),
        key.also?.length ? fill(qsTr("Its public part is also in %1."), key.also.map(brief).join(", ")) : "",
        unfound(key),
        found ? telling(key, date)
            : key.hosts.length ? fill(qsTr("Used for: %1."), key.hosts.map(brief).join(", ")) : ""
    ].filter(line => line !== "").join("\n");
}

/** Returns what is told of a secret part that the person has not said to be theirs: what is missing. */
function unsaidFacts(key) {
    // Such a part is most likely somebody else's, so saying yes is not made to sound like a formality.
    if (key.shared.length)
        return qsTr("A secret part is here that is also used elsewhere. You have not said that the key is yours.");
    if (key.secret === "part")
        return qsTr("A secret part is here, but not all of it, and you have not said that the key is yours.");
    return (key.secret === "card" ? qsTr("The secret part is on a card.") : qsTr("Both parts are here."))
        + " " + qsTr("All that is missing is your word that it is yours.");
}

/** Returns what is told of a key that is chosen. What counts most comes first, as there may not be room for all. */
function facts(key, now, date) {
    if (key.kind === "ssh")
        return sshFacts(key, date);
    const served = (key.uses ?? []).filter(use => use !== "certify" || key.uses.length === 1)
        .map(use => uses[use] ?? "");
    const found = "known" in key;
    const unverified = !found && key.state === "good" && key.secret === "none" && !key.trusted;
    return [
        brief(key.address),
        [served.length ? qsTr("For %1.").arg(served.join(qsTr(" and "))) : "",
            shown(key.make) ? shown(key.make) + "." : "",
            key.ends === undefined ? "" : ending(key, now, date) + "."].filter(part => part).join(" "),
        key.state === "revoked" ? qsTr("It was taken back and is not to be used any more.") : found ? ""
            : isUnsaid(key) ? unsaidFacts(key)
            : secrets[key.secret] ?? "",
        shown(key.fingerprint),
        found ? news(key, date) : key.comparable || key.own ? ""
            : qsTr("It has more or longer names than can be compared, so it cannot be trusted here."),
        unverified ? qsTr("Not verified: its fingerprint has not been compared with its owner. If it is your own, " +
            "take in a backup that has the secret part, then choose \"This key is mine\".") : "",
        otherNames(key)
    ].filter(line => line !== "").join("\n");
}

/** Returns what stands beside a key that was found. */
function foundAs(key) {
    if (key.state === "revoked")
        return qsTr("Taken back");
    if (key.private)
        return qsTr("With the secret part");
    return !key.known ? qsTr("New") : key.changes ? qsTr("Changes the one here") : qsTr("Here already");
}

/**
 * Returns the ids of the keys to ask about after some that were found are taken in: those that brought a secret part
 * and can be said to be one's own. `keys` are all that are here then.
 */
function toBeAsked(taken, keys) {
    return taken.filter(one => one.private && keys.some(key => key.id === one.id && key.actions.includes("own")))
        .map(one => one.id);
}

/** Returns what taking in a key that was found does beside adding it, as sentences, or an empty text. */
function news(key, date) {
    const changes = key.changes ?? {}, list = names => names.some.map(brief).join(", ")
        + (names.count > names.some.length ? qsTr(" and %1 more").arg(names.count - names.some.length) : "");
    return [
        changes.revoked ? qsTr("The key here is taken back. It can then not be used for signing any more, nor for " +
            "encrypting to it, and this cannot be undone.") : "",
        changes.lost ? qsTr("Parts that are taken back: %1. This cannot be undone.")
            .arg(changes.lost) : "",
        changes.added ? qsTr("New parts: %1.").arg(changes.added) : "",
        changes.ends ? changes.ends[0] === null ? qsTr("It does not end any more.")
            : qsTr("Its new end is %1.").arg(date(changes.ends[0])) : "",
        changes.names ? fill(qsTr("New names: %1."), list(changes.names)) : "",
        changes.dropped ? fill(qsTr("Names that are taken back: %1."), list(changes.dropped)) : "",
        key.private ? qsTr("The secret part comes with it. Take it in only from a backup of your own.") : ""
    ].filter(part => part).join(" ");
}

/** Returns what news() tells, and for a file of a secret key that is copied, or not, where it is then. */
function telling(key, date) {
    if (key.here)
        return fill(qsTr("It is here already, as %1."), brief(key.here));
    const told = news(key, date);
    if (key.kind !== "ssh" || !key.private)
        return told;
    const copy = key.copy ? fill(qsTr("A copy is made as ~/.ssh/%1."), shown(key.copy))
        : qsTr("A copy is made in ~/.ssh, under a name that no file there has.");
    return told + " " + copy + " " + qsTr("The file that you chose stays where it is.");
}

/** Returns the question before keys that were found are taken in, or an empty text when nothing is to be asked. */
function beforeTaking(keys, date) {
    // What is here already is not taken in, so nothing is asked of it.
    const most = 4, changing = keys.filter(key => !key.here).map(key => [key, telling(key, date)])
        .filter(([_, told]) => told !== "");
    if (changing.length === 0)
        return "";
    // Those that are left out are the ones that do least.
    const weight = key => key.changes?.revoked ? 0 : key.private ? 1 : key.changes?.lost ? 2 : 3;
    changing.sort((a, b) => weight(a[0]) - weight(b[0]));
    return changing.slice(0, most).map(([key, told]) => wholeName(key) + ":\n" + told).join("\n\n") + "\n\n"
        + (changing.length > most ? qsTr("Others that change: %1.").arg(changing.length - most) + "\n\n" : "")
        + (keys.length === 1 ? qsTr("Take it in?") : qsTr("Take them in?"));
}

/** Returns the keys of one's own, among all that are here, that have the name or the address of another key. */
function sameName(key, keys) {
    const called = one => [one.name, one.address].map(text => shown(text).trim().toLowerCase()).filter(text => text);
    return keys.filter(one => one.own && one.id !== key.id && called(one).some(text => called(key).includes(text)));
}

/** Returns the fingerprint of a key on two lines, to be compared or read out. */
function toCompare(key) {
    const parts = shown(key.fingerprint).split(" "), half = Math.ceil(parts.length / 2);
    return parts.length < 2 ? parts[0] : parts.slice(0, half).join(" ") + "\n" + parts.slice(half).join(" ");
}

/** Returns the name for a file with something of a key, with only letters that every drive takes. */
function fileName(key, action) {
    const name = nameOf(key).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
        .replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 40);
    return (name || "key") + ({ backup: "-secret", revocation: "-revocation" }[action] ?? "")
        + (key.kind !== "ssh" ? ".asc" : action === "backup" ? ".key" : ".pub");
}

/**
 * Returns the keys to remind of today: one's own that end soon, or ended no longer ago than that, that can be renewed
 * here and were not told of today. `told` has the ids of those that were.
 */
function due(keys, now, told) {
    return sorted(keys.filter(key => isPressing(key, now) && isRenewable(key) && daysLeft(key, now) >= -early
        && !told.includes(key.id)), now);
}

/** Returns the ids of the keys that were told of on a day, from the text of the file that remembers it. */
function toldOn(day, text) {
    let said = null;
    try {
        said = JSON.parse(text);
    } catch (error) {
        // There is none yet, or it was cut short.
    }
    return said?.day === day && Array.isArray(said.keys) ? said.keys : [];
}

/** Returns the text of that file after some keys were told of. */
function remembered(day, ids) {
    return JSON.stringify({ day: day, keys: ids }) + "\n";
}

/** Returns what the reminder says of some keys. */
function reminder(keys, now, date) {
    const most = 5, lines = keys.slice(0, most).map(key => wholeName(key) + ": "
        + ending(key, now, date).toLowerCase() + ".");
    if (keys.length > most)
        lines.push(qsTr("And %1 more.").arg(keys.length - most));
    return (keys.length === 1 ? qsTr("A key of yours is to be renewed.") : qsTr("Keys of yours are to be renewed."))
        + "\n\n" + lines.join("\n");
}

const problems = {
    broken: qsTr("The script that looks after the keys has ended. Try again."),
    stopped: qsTr("Stopped. What was done until then stays."),
    failed: qsTr("It could not be done."),
    slow: qsTr("It took too long and was stopped."),
    large: qsTr("That is too large."),
    unlisted: qsTr("The keys could not be read."),
    gone: qsTr("That key is not here any more."),
    impossible: qsTr("That cannot be done with this key."),
    cancelled: qsTr("No password was given, so it was not done."),
    wrong: qsTr("The password was wrong, so it was not done."),
    locked: qsTr("No password was given, or not the right one, so it was not done."),
    prompt: qsTr("The window that asks for passwords cannot be shown. Install pinentry-qt, and begin a new session."),
    open: qsTr("This key has no password, and a backup without one could be used by whoever finds it. Give it a " +
        "password first."),
    partly: qsTr("The key is renewed, but not all of its parts. Renew it once more."),
    halfway: qsTr("Some parts of the key have the new password and others the old one. Change it once more, and give " +
        "each part the password that it has."),
    remains: qsTr("The secret part is deleted, but the public part could not be, so the key is still here. Look at " +
        "the folder where it is kept, and try again."),
    kept: qsTr("The secret part could not be deleted, or not all of it, so the key is still here. Try again."),
    changed: qsTr("The key has changed since it was shown. Look at it again."),
    foreign: qsTr("The file takes back a key that is not here."),
    name: qsTr("A name has letters, and none of < > ( ) @ \"."),
    label: qsTr("A name has letters that can be seen, at most 100."),
    address: qsTr("That is no address, such as anna@example.org."),
    unread: qsTr("The file could not be read."),
    unreadable: qsTr("The key in that file is damaged, or of a kind that ssh does not read any more."),
    public: qsTr("That file has only the public part of a key. Choose the one with the secret part."),
    hardware: qsTr("That key belongs to a security key, and is of no use without it. Copy its files by hand."),
    crowded: qsTr("That file has more in it than one key, and this window keeps to files with one. Put each key in a " +
        "file of its own."),
    occupied: qsTr("That file is not written over: it holds a secret key or cannot be read, or it is in a folder " +
        "where keys are kept. Choose another name."),
    placeless: qsTr("There is no folder in memory to work in (XDG_RUNTIME_DIR). Begin a new session."),
    present: qsTr("That key is here already."),
    nofolder: qsTr("That folder is not there any more."),
    inuse: qsTr("There is a file of that name, or one that belongs to it. Choose another name."),
    reserved: qsTr("ssh uses that name for something else. Choose another one."),
    pubname: qsTr("A name that ends in .pub is that of a public part. Leave the ending out."),
    slash: qsTr("A name has no \"/\". The folder is chosen with the buttons."),
    leading: qsTr("A name does not begin with \".\" or \"-\"."),
    control: qsTr("A name has only letters that can be seen."),
    long: qsTr("That name is too long."),
    certname: qsTr("A name that ends in -cert is where the certificate of another key is looked for. Choose another."),
    odd: qsTr("A name has no \"\\\" and no \"${\"."),
    included: qsTr("The settings of SSH read files there as more settings, and ssh would then not start. Choose " +
        "another name or folder."),
    untold: qsTr("The settings of SSH, or a file that they include, are too large to be read here or cannot be, so " +
        "it is not known what they read. No key goes into a folder below ~/.ssh."),
    computer: qsTr("That is no address of a computer, such as 192.168.1.30 or box.example.org."),
    account: qsTr("That is no name of an account. It has letters, digits and . _ - only."),
    ported: qsTr("The port does not stand behind the address. Go back, and type it in its own place."),
    port: qsTr("A port is a number from 1 to 65535. It is 22 where nobody has chosen another."),
    hostname: qsTr("A name for a computer has letters, digits and . _ - only."),
    unnamed: qsTr("The settings of SSH do not have that computer any more."),
    unsearched: qsTr("The settings of SSH, or a file that they include, cannot be read here or are too large or too " +
        "many. They may name the key, so nothing was renamed."),
    halfway: qsTr("A new name for a key was begun and is not finished, as others can change files in ~/.ssh. " +
        "Choose no key, and press \"Close to others\"."),
    unfinished: qsTr("A new name for a key was begun and can be neither finished nor taken back. Look which name the " +
        "key has in ~/.ssh and in ~/.ssh/config, and then delete ~/.ssh/.mgem-renaming."),
    resettled: qsTr("The settings of SSH have changed meanwhile, so nothing was renamed. Try again."),
    keyless: qsTr("There is no key in that file."),
    many: qsTr("There are too many keys in that file."),
    unimported: qsTr("It could not be taken in. A key without a name is not."),
    unwritten: qsTr("It could not be saved there."),
    readonly: qsTr("The settings of SSH have no right to be written, so nothing was changed."),
    unclear: qsTr("Type a whole address, or a whole fingerprint of 40 digits and letters."),
    server: qsTr("The setting keyServer is no address of a key server."),
    offline: qsTr("The server could not be reached."),
    nothing: qsTr("The server has no such key."),
    nameless: qsTr("The server gives no name with that key, so it cannot be taken in. Ask its owner for the file."),
    untyped: qsTr("That is not the name of the key. Nothing was deleted.")
};

/** Returns a sentence for a problem of the scripts. `more` is what was answered with it. */
function refusal(problem, more) {
    if (problem === "present" && more?.name)
        return fill(qsTr("That key is here already, as %1."), brief(more.name));
    if (problem === "pointed")
        return fill(qsTr("%1 is a link to this key and would lead to nothing, so nothing is renamed."),
            brief(more?.name));
    return problems[problem] ?? problems.failed;
}
