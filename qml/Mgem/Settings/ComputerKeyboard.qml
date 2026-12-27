// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import "Keyboard.js" as Keyboard

/*! The keyboard as it is set for the whole computer, at installation or with localectl. */
Scope {
    /*! Its \c layouts and \c options, as Keyboard.computer returns them. */
    readonly property var keyboard: Keyboard.computer(xorg.text(), virtualConsole.text())

    WatchedFile { id: xorg; place: "/etc/X11/xorg.conf.d/00-keyboard.conf" }
    WatchedFile { id: virtualConsole; place: "/etc/vconsole.conf" }
}
