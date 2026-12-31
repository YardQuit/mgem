// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

/*
    Returns what is said of a trouble that Login tells, or undefined for one that is not known. It depends on whether
    the person was chosen in the list or typed a username, and never on whether there is such an account.
*/
function words(trouble, chosen) {
    return ({
        refused: chosen ? qsTr("Not the password, or this account cannot log in now.")
            : qsTr("Not the username or the password, or this account cannot log in now."),
        slow: qsTr("Could not check the password. Ctrl+Alt+F3 has a text login."),
        session: qsTr("The session could not be started. Choose another."),
        greetd: qsTr("Nobody can be logged in now. Press Ctrl+Alt+F3 for a text login.")
    })[trouble];
}
