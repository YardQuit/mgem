// SPDX-License-Identifier: GPL-3.0-or-later
// What the SSH window shows of the keys that may log in.
.pragma library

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

/** Returns what is written beside a key. */
function detail(key) {
    const kind = key.kind.startsWith("sk-") ? "Security key" : key.kind === "ssh-rsa" ? "RSA" : key.kind === "ssh-ed25519" ? "Ed25519"
        : key.kind.startsWith("ecdsa-") ? "ECDSA" : key.kind;
    return (/(^|,)cert-authority(,|$)/i.test(key.options) ? "Lets in all it has signed, " : key.options !== "" ? "With limits, " : "") + kind;
}

/** Whether \a text can be the line of a public key. A private one is not to be pasted here. */
function looksRight(text) {
    return /^\s*(ssh|ecdsa|sk)-\S+\s+AAAA\S+/.test(text);
}
