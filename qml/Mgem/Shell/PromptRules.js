// SPDX-License-Identifier: GPL-3.0-or-later
// What the password prompt says about a request.
.pragma library
.import "../Files/Listing.js" as Listing

/**
 * Returns what is to be said below the box, or an empty text. `request` is one as agent.py
 * describes it, or null.
 */
function notice(request) {
    if (!request)
        return "";
    // Such as that the account is locked for some minutes.
    if (request.said)
        return Listing.shown(request.said);
    if (request.trouble === "check")
        return qsTr("The password could not be checked. Try again.");
    if (request.trouble === "password") {
        return request.finger ? qsTr("Not the password. Try again, or touch the fingerprint reader.")
            : qsTr("Not the password. Try again.");
    }
    if (request.trouble === "finger")
        return request.finger ? qsTr("Not recognised. Touch again, or type the password.") : qsTr("Not recognised. Type the password.");
    return request.finger ? qsTr("Or touch the fingerprint reader.") : "";
}
