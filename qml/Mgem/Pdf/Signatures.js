.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// What is said of the signatures of a PDF. They are as read.py tells them, the oldest first.

// How many are told of one by one, so that the window with them stays on the screen.
const MOST = 3;

/** Returns the few words for all signatures of a document that stand beside its pages, or an empty text for none. */
function brief(signatures) {
    if (!signatures.length)
        return "";
    if (signatures.some(one => one.state === "altered"))
        return qsTr("Signature does not hold");
    const good = signatures.filter(one => one.state === "unchanged"), last = good[good.length - 1];
    if (!last)
        return qsTr("Signed, not checked");
    if (good.length < signatures.length)
        return qsTr("Signed, not all checked");
    if (last.later)
        return qsTr("Signed, added to since");
    if (last.trust === "expired")
        return qsTr("Signed, certificate not valid today");
    return last.trust === "trusted" ? qsTr("Signed") : qsTr("Signed, by whom is not certain");
}

/**
    Returns what is known of one signature. \a moment writes a date and its time. What comes out of the certificate
    stands on lines of its own after the rest, since anyone can put whole sentences in one.
*/
function told(signature, moment) {
    if (signature.state === "altered")
        return qsTr("A signature does not hold: the document, or the signature itself, was changed after signing.");
    if (signature.state === "unchecked")
        return qsTr("There is a signature that cannot be checked. It may be of an old or uncommon kind, or damaged.");
    return [
        signature.later ? qsTr("What was signed is unchanged, but something was added to the file after that.")
            : qsTr("The document is as it was signed."),
        signature.trust === "trusted" ? qsTr("This computer trusts the issuer of the certificate.")
            : signature.trust === "expired"
            ? qsTr("This computer trusts the issuer of the certificate, but the certificate is not valid today.")
            : qsTr("This computer does not know who issued the certificate, so anyone can have chosen the name in it."),
        ...named(signature),
        signature.time ? qsTr("Time, by the signer's own clock:") + " " + moment(new Date(signature.time)) : ""
    ].filter(line => line).join("\n");
}

// Returns what a certificate says of its owner and its issuer, each on a line of its own.
function named({ signer, issuer }) {
    return [[qsTr("Name in the certificate:"), signer.name], [qsTr("Firm:"), signer.firm],
            [qsTr("Mail:"), signer.mail], [qsTr("Issuer:"), issuer]]
        .filter(([, value]) => value).map(([label, value]) => label + " " + value);
}

/** Returns what is known of a certificate to sign with, as read.py tells it. \a moment writes a date and its time. */
function certificate(identity, moment) {
    return [
        identity.trust === "trusted" ? qsTr("This computer trusts the issuer of this certificate.")
            : qsTr("This computer does not know who issued this certificate. Someone who gets the document may not be "
                + "able to tell that the signature is yours."),
        ...named(identity),
        qsTr("Valid until:") + " " + moment(new Date(identity.ends))
    ].join("\n");
}

/** Returns the lines of text of a signature by a certificate at a \a date, as signing.py writes them on the page. */
function lines({ signer }, date) {
    const two = number => String(number).padStart(2, "0"), ahead = -date.getTimezoneOffset(), far = Math.abs(ahead);
    return [signer.name || signer.mail || signer.firm,
        `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())} `
        + `${two(date.getHours())}:${two(date.getMinutes())} `
        + `${ahead < 0 ? "-" : "+"}${two(Math.floor(far / 60))}:${two(far % 60)}`].filter(line => line);
}

/** Returns why a document is not signed, for a problem of read.py's. The text is empty if it is not about signing. */
function refusal(problem) {
    return {
        wrong: qsTr("That is not the password of the certificate."),
        nokey: qsTr("The file has no key to sign with. It has to be the one with your certificate and its key."),
        unread: qsTr("The file with the certificate cannot be read. It has to be a .p12 or .pfx file."),
        expired: qsTr("The certificate is no longer valid, so nothing can be signed with it."),
        early: qsTr("The certificate is not valid yet, so nothing can be signed with it."),
        unfit: qsTr("The certificate is not one for signing documents."),
        swapped: qsTr("The certificate is not the one that was shown. Nothing was signed."),
        locked: qsTr("The document has a password or limits what may be done with it, and cannot be signed here."),
        forbidden: qsTr("The document does not allow any more signatures."),
        unsigned: qsTr("No signature could be made that holds. Nothing was saved."),
        signedown: qsTr("A signed document is saved as another file, never in place of the old one."),
        broken: qsTr("The document cannot be signed. It may be damaged.")
    }[problem] ?? "";
}

/** Returns what is known of all signatures: first of those that are not good, then of the newest. */
function report(signatures, moment) {
    const newest = Array.from(signatures).reverse(), rank = { altered: 0, unchecked: 1, unchanged: 2 };
    const shown = newest.sort((one, other) => rank[one.state] - rank[other.state]).slice(0, MOST);
    const left = signatures.length - shown.length;
    return shown.map(one => told(one, moment)).concat(
        left ? qsTr("Signatures that are not shown here: %1").arg(left) : [],
        signatures.some(one => one.trust === "trusted")
            ? qsTr("Whether a certificate was taken back since is not looked up.") : []).join("\n\n");
}
