// SPDX-License-Identifier: GPL-3.0-or-later
// The name of the computer, in the network and for its users.
.pragma library

/** Whether a computer can have this name: letters from a to z, digits and hyphens, but none first or last, and at most 63. */
function isValid(name) {
    return /^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/.test(name);
}

/** Returns what a person is told when hostnamectl did not change the name. Takes what it wrote about it, in English. */
function reason(errors) {
    if (/access denied|authentication required|not authorized|permission denied/i.test(errors))
        return qsTr("Without the password the name cannot be changed.");
    if (/timed out/i.test(errors))
        return qsTr("The name was not changed. The password was waited for too long.");
    const said = errors.trim().split("\n")[0].replace(/^Could not set [a-z ]*: /, "").slice(0, 200);
    return said ? qsTr("The name was not changed: %1").arg(said) : qsTr("The name could not be changed.");
}
