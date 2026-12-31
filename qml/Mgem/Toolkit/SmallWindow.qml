// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    The window of a small program, such as the Control Panel. On a desktop it has the frame of an accessory, with a sizer.
    Where windows are laid out it has the place and the frame that any other gets, so what is in it has to do with less.
*/
FrameWindow {
    id: win

    /*! How the window is to look where it is, and what is to know its usual size, as WindowMode has it. */
    required property var mode
    /*! The smallest it can be made on a desktop. */
    property size least: Qt.size(implicitWidth, implicitHeight)

    form: mode.form === Frame.Full ? Frame.Accessory : mode.form
    corner: mode.corner
    resizable: true
    minimumSize: form === Frame.Accessory ? least : Qt.size(200, 150)

    Binding {
        // Another window of the program can have its place.
        when: win.visible
        target: win.mode
        property: "usual"
        value: Qt.size(win.implicitWidth, win.implicitHeight)
    }
}
