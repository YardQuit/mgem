// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    For a program of which there is one window, which can be given something to choose. The command that starts it puts
    that in MGEM_CHOOSE, and hands it to the one that is running when there is one.
*/
Scope {
    id: summoned

    /*! The application id of the program. */
    required property string program

    /*! \a which is to be chosen in the window; empty for nothing. */
    signal chosen(which: string)

    WindowList { id: windows }

    IpcHandler {
        target: "window"

        function front(which: string) {
            summoned.chosen(which);
            windows.goTo(summoned.program);
        }
    }

    Component.onCompleted: chosen(Quickshell.env("MGEM_CHOOSE") ?? "")
}
