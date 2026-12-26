// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Wayland

/*!
    Darkens one screen, over everything, as a sign that it goes off soon. Clicks go through it.
    When it goes off it is all black, since a screen that comes on may show its last picture
    for a moment, also when the session has been locked meanwhile.
*/
PanelWindow {
    property bool black: false

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: black ? "#ff000000" : "#a0000000"
    mask: Region {}
    WlrLayershell.namespace: "mgem-dim"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
}
