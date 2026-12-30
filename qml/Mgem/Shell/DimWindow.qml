// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Toolkit

/*!
    Darkens one screen, over everything, as a sign that it goes off soon. Clicks go through it.
    When it goes off it is all black, since a screen that comes on may show its last picture
    for a moment, also when the session has been locked meanwhile. While it \l{hides} the session
    from someone who is back before the lock, it keeps the mouse, the keyboard and Hyprland's
    shortcuts from it too.
*/
PanelWindow {
    id: cover

    property bool black: false
    /*! Whether nothing that is done here is to reach the session. */
    property bool hides: false
    /*! What is to be read on the black, or empty. */
    property string text: ""

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: black ? "#ff000000" : "#a0000000"
    mask: hides ? null : nowhere
    WlrLayershell.namespace: "mgem-dim"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: hides ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Region { id: nowhere }

    ShortcutInhibitor { window: cover; enabled: cover.hides }

    Label {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, Theme.fontSize * 40)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: "white"
        text: cover.text
    }
}
