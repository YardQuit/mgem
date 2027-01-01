// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

/*!
    A small picture of a screen or of a window as it is when this is made, as large as fits in \l room. Hyprland draws a
    window that is hidden or on another workspace too, but none that lies beyond the edge of its screen.
*/
ScreencopyView {
    /*! The name of a screen, or empty for a window. */
    property string screenName
    /*! The address of a window as hyprctl has it, with 0x before it. */
    property string address
    property size room: Qt.size(160, 90)

    /*! Whether there is a picture. */
    readonly property bool there: hasContent

    captureSource: screenName ? Quickshell.screens.find(screen => screen.name === screenName) ?? null
        : Hyprland.toplevels.values.find(window => "0x" + window.address === address)?.wayland ?? null
    constraintSize: room
}
