// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    Tells other programs whether to be light or dark. They ask for the desktop's
    colour scheme, through the portal or directly. GNOME keeps its own choice in
    the same place, so bin/mgem-session puts that back when the session ends.
*/
Scope {
    id: look

    /*! Whether programs should be dark. */
    required property bool dark

    onDarkChanged: Qt.callLater(tell)
    Component.onCompleted: tell()

    function tell() {
        // A running one is started again when it is done.
        if (setter.running)
            setter.again = true;
        else
            setter.running = true;
    }

    Process {
        id: setter
        property bool again: false
        command: ["gsettings", "set", "org.gnome.desktop.interface", "color-scheme",
            look.dark ? "prefer-dark" : "prefer-light"]
        onExited: code => {
            if (code !== 0)
                console.warn("Programs cannot be told whether to be light or dark.");
            if (again) {
                again = false;
                Qt.callLater(look.tell);
            }
        }
    }
}
