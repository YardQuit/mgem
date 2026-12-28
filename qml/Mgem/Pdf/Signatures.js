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
    const { name, firm, mail } = signature.signer;
    return [
        signature.later ? qsTr("What was signed is unchanged, but something was added to the file after that.")
            : qsTr("The document is as it was signed."),
        signature.trust === "trusted" ? qsTr("This computer trusts the issuer of the certificate.")
            : signature.trust === "expired"
            ? qsTr("This computer trusts the issuer of the certificate, but the certificate is not valid today.")
            : qsTr("This computer does not know who issued the certificate, so anyone can have chosen the name in it."),
        ...[[qsTr("Name in the certificate:"), name], [qsTr("Firm:"), firm], [qsTr("Mail:"), mail],
            [qsTr("Issuer:"), signature.issuer],
            [qsTr("Time, by the signer's own clock:"), signature.time ? moment(new Date(signature.time)) : ""]]
            .filter(([, value]) => value).map(([label, value]) => label + " " + value)
    ].join("\n");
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
