// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Hyprland
import Mgem.Toolkit

/*! The seconds that are left, in a corner of the screen in use. The mouse and the keyboard go through it. */
Scope {
    id: countdown

    /*! How many seconds there are. */
    required property int seconds

    /*! They are over, and nothing of them is on the screen any longer. */
    signal over
    /*! There may be no picture any longer. \a why is as in PictureRules.read. */
    signal closed(why: string)

    property int left: seconds

    ScreenFacts { onClosed: why => countdown.closed(why) }

    Timer {
        interval: 1000
        repeat: true
        running: countdown.left > 0
        onTriggered: countdown.left--
    }
    // Hyprland draws the screen without it first.
    Timer { interval: 150; running: countdown.left <= 0; onTriggered: countdown.over() }

    PanelWindow {
        visible: countdown.left > 0
        anchors { bottom: true; right: true }
        margins { bottom: 24; right: 24 }
        implicitWidth: Theme.fontSize * 6
        implicitHeight: implicitWidth
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {}
        WlrLayershell.namespace: "mgem-countdown"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            anchors.fill: parent
            radius: Theme.corner
            color: Theme.paper
            border.width: 1
            border.color: Theme.ink

            Label {
                anchors.centerIn: parent
                text: countdown.left
                font.pixelSize: Theme.fontSize * 3
            }
        }
    }
}
