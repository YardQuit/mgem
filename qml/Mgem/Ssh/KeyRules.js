// SPDX-License-Identifier: GPL-3.0-or-later
// What the SSH window shows of the keys that may log in.
.pragma library
.import Mgem.Files as Files

/**
 * Returns the answer of keys.py: the \c keys, each with its \c key, \c kind, \c print, \c name and
 * \c options, the number of \c odd lines, and whether there are \c more files. Null when it is none.
 */
function read(text) {
    try {
        const said = JSON.parse(text);
        return Array.isArray(said.keys) ? said : null;
    } catch (error) {
        return null;
    }
}

/** Returns the options of a key without what stands in quotes in them. */
function bare(options) {
    return options.replace(/"(?:\\"|[^"])*"/g, "").toLowerCase().split(",");
}

/** Whether a key logs nobody in by itself, and only signs others that may. */
function signs(key) {
    return bare(key.options).includes("cert-authority");
}

/** Whether a key can only start the one program that its line names. */
function isBound(key) {
    return bare(key.options).some(option => option.startsWith("command="));
}

/** Returns the kind of a key. */
function kind(key) {
    return key.kind.startsWith("sk-") ? "Security key" : key.kind === "ssh-rsa" ? "RSA" : key.kind === "ssh-ed25519" ? "Ed25519"
        : key.kind.startsWith("ecdsa-") ? "ECDSA" : key.kind;
}

/** Returns what a key is called. */
function nameOf(key) {
    return Files.Listing.shown(key.name) || qsTr("Without a name");
}

/** Returns what there is to know of a key that is chosen. */
function facts(key) {
    return [signs(key) ? qsTr("The keys that it has signed can log in as you.")
            : isBound(key) ? qsTr("Can run one command as you, and nothing else.") : qsTr("Can log in as you."),
        qsTr("%1, %2 bits.").arg(kind(key)).arg(key.bits), key.print, Files.Listing.shown(key.options)]
        .filter(line => line !== "").join("\n");
}

/** Returns what read() found besides the keys, as sentences. */
function notes(found) {
    return [found.odd > 0 ? qsTr("Lines that cannot be read: %1").arg(found.odd) : "",
        found.more ? qsTr("Keys in authorized_keys2 may log in too.") : ""].filter(text => text !== "");
}

/** Returns what is written beside a key. */
function detail(key) {
    return kind(key) + (signs(key) ? qsTr(", lets in all it has signed") : isBound(key) ? qsTr(", one command only")
        : key.options !== "" ? qsTr(", with limits") : "");
}

/** Whether a key logs in from anywhere, at any time, and to anything. */
function isFree(key) {
    return !signs(key) && !bare(key.options).some(option => /^(command|from|expiry-time)=/.test(option));
}

/** Whether nobody could log in freely with a key any more if this one were taken away, or not at all, where `found` is
    what read() gave. One that signs others is the last when no other does so either. */
function isLast(key, found) {
    const others = found.keys.filter(one => one.key !== key.key);
    if (found.more || others.some(isFree))
        return false;
    return signs(key) ? !others.some(signs) : isFree(key) || others.every(signs);
}

/** Whether \a text can be the line of a public key, and has nothing of a secret one. */
function looksRight(text) {
    return /^\s*(ssh|ecdsa|sk)-\S+\s+AAAA\S+/.test(text) && !/PRIVATE KEY/i.test(text);
}

/** Returns why \a text is not looked at, or nothing when it looks right or is empty. */
function refusal(text) {
    return text.trim() === "" || looksRight(text) ? ""
        : /PRIVATE KEY/i.test(text)
            ? qsTr("That is the secret part of a key. Take the line of the file that ends with .pub.")
        : qsTr("That is no public key");
}
