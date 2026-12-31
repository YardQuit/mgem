// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    Triggers when this program's windows had the keyboard and have lost it, for a program that has the screen alone and
    can be started again. Qt does not give the keyboard back to a window that had it when the last keyboard went, as all
    do on the way to a text console: the keys come to the window, but nothing in it takes them. A new process has them.
*/
Timer {
    /*! Whether the program may end now, as when no password is being checked. */
    property bool free: true

    // One that has never had it waits for the first keyboard, and would lose nothing by waiting on.
    property bool had: false
    readonly property bool has: Qt.application.state === Qt.ApplicationActive
    onHasChanged: if (has) had = true

    // The keyboard goes from one screen's window to another's in less.
    interval: 500
    running: had && !has && free
}
