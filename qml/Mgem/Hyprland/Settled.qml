// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    A yes or no that takes what \l now says once that has stayed for a few seconds. A plug that sits
    loose changes it several times over.
*/
Timer {
    /*! What is said at this moment. */
    property bool now: false
    /*! What it has stayed at. */
    property bool value: false
    /*! Whether \l value has been taken from \l now at all. */
    property bool known: false

    interval: 3000
    running: true
    onNowChanged: restart()
    onTriggered: {
        value = now;
        known = true;
    }
}
