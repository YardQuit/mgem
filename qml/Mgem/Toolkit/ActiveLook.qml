// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Wayland

/*!
    Tells whether a window is to look active. It stays so while a menu of the bar, the launcher
    or the password prompt has the keyboard, for as long as the compositor calls the window the
    active one. Where the compositor does not tell, the window with the keyboard looks active.
*/
Scope {
    id: look

    /*! Whether the window has the keyboard. */
    required property bool hasKeyboard
    /*! Whether the window is to look active. */
    readonly property bool active: own ? toplevel === own : hasKeyboard

    readonly property Toplevel toplevel: ToplevelManager.activeToplevel
    // The compositor's name for this window. Nothing says which it is, and another window can have the
    // same title, but the active one is this one while it has the keyboard.
    property Toplevel own: null

    // The keyboard and the active window change one after the other, in any order. In between, the
    // active one may be another window, so it is taken for this one only when both have lasted a while.
    function settle() {
        if (hasKeyboard && toplevel)
            settling.restart();
        else
            settling.stop();
    }

    onHasKeyboardChanged: settle()
    onToplevelChanged: settle()

    Timer {
        id: settling
        interval: 100
        onTriggered: look.own = look.toplevel
    }
}
