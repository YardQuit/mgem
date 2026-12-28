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

/** Returns what a document holds that is not shown here, by its kind as read.py tells it, for who is to sign it. */
function unseen(kinds) {
    const names = {
        print: qsTr("marks that are only seen in print"),
        mark: qsTr("marks that are hidden, or of a kind that is not shown here"),
        layer: qsTr("parts that can be in a layer that is switched off"),
        script: qsTr("scripts, which can change what other programs show"),
        action: qsTr("actions that can show or hide something, or start a program or open an address"),
        file: qsTr("attached files"),
        other: qsTr("pictures or drawings with another one for print or from another file"),
        form: qsTr("a second form of the kind XFA, which other programs can show in place of these pages"),
        look: qsTr("a form that other programs draw anew from what is filled in, which can look different")
    };
    const found = Object.keys(names).filter(kind => kinds[kind]).map(kind => "- " + names[kind]
        + (kinds[kind].length ? " (" + pagesOf(kinds[kind]) + ")" : ""));
    return [qsTr("The document holds what is not shown here, and you would sign that too:"), ...found, "",
        qsTr("Go on only if you know what it is.")].join("\n");
}

// Returns the names of pages, by their numbers from 0. Of many only the first are named.
function pagesOf(pages) {
    const some = pages.slice(0, 10).map(page => page + 1).join(", ") + (pages.length > 10 ? "..." : "");
    return pages.length === 1 ? qsTr("page %1").arg(some) : qsTr("pages %1").arg(some);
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
        unusable: qsTr("Nothing can be signed with this certificate here. Its key may be of a kind that is not known."),
        damaged: qsTr("The document is not written as a PDF is to be, and other programs could show something else "
            + "than is seen here. It cannot be signed."),
        unclear: qsTr("Something in the document looks like a signature and is none, such as an attached signed "
            + "document. Yours could not be checked beside it, so the document cannot be signed."),
        room: qsTr("There is no room on the disk for a copy of the document, and only a copy that nobody else can "
            + "change is signed. Make room, and open it again."),
        noteless: qsTr("Someone who signed the document allows no notes and marks. Take yours back to sign it."),
        unseen: qsTr("The signature would not be seen there. Nothing was saved. Choose another place."),
        stopped: qsTr("Given up. Nothing was signed."),
        unsigned: qsTr("No signature could be made that holds and leaves the document as it is shown. Nothing was "
            + "saved."),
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
