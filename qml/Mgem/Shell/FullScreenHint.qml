// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Mgem.Toolkit

/*!
    Says for a moment which key ends the full screen, when that key or the View menu has given it to a window. Without a
    key there is nothing to say. The mouse and the keyboard go through it. hyprland/fullscreen.lua tells of both.
*/
Scope {
    id: hint

    /*! The key as it is shown to people, or empty. */
    property string key: ""
    /*! Whether nothing is to be shown now. */
    property bool quiet: false

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "custom" && event.data === "mgem-whole")
                shown.restart();
            else if (event.name === "custom" && event.data === "mgem-whole-over")
                shown.stop();
        }
    }

    Timer { id: shown; interval: 3000 }

    // A new one each time, so that it opens on the screen in use.
    LazyLoader {
        active: shown.running && hint.key !== "" && !hint.quiet

        PanelWindow {
            id: panel
            anchors.top: true
            margins.top: 24
            implicitWidth: words.implicitWidth + 36
            implicitHeight: words.implicitHeight + 20
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            mask: Region {}
            WlrLayershell.namespace: "mgem-full-screen"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            Rectangle {
                anchors.fill: parent
                radius: Theme.corner
                color: Theme.paper
                border.width: 1
                border.color: Theme.ink

                Label {
                    id: words
                    anchors.centerIn: parent
                    text: qsTr("%1 ends full screen").arg(hint.key)
                }
            }
        }
    }
}
