// SPDX-License-Identifier: GPL-3.0-or-later
// What the password prompt says about a request.
.pragma library
.import "../Files/Listing.js" as Listing

/**
 * Returns what is to be done as the prompt shows it, from the \a text of polkit, which can hold what a program chose. It
 * is one paragraph, and signs that cannot be seen are shown as a mark.
 */
function words(text) {
    // The file that the text comes from can have it in several lines.
    return Listing.shown(text.replace(/[ \t\r]*\n[ \t\r\n]*/g, " ")).trim();
}

/**
 * Returns what is to be said below the box, or an empty text. `request` is one as mgem-polkit-agent
 * describes it, or null. `lost` is why what was typed is gone: "early" when it came too soon, "once" when another
 * window has taken the keyboard, "again" when that is not fought any longer, and else empty.
 */
function notice(request, lost) {
    if (!request)
        return "";
    if (lost === "again")
        return qsTr("Another window keeps taking the keyboard. Close it to type an answer.");
    if (lost === "once")
        return qsTr("Another window took the keyboard. Wait a moment, then type the answer from the beginning.");
    if (lost === "early")
        return qsTr("That was too early. Wait a moment, then type the answer from the beginning.");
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
