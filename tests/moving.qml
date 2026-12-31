// SPDX-License-Identifier: GPL-3.0-or-later
// A screen that changes all over in every frame, with more colours than a GIF has, for tests/recording.sh longest.
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        id: win
        anchors { top: true; bottom: true; left: true; right: true }
        WlrLayershell.namespace: "mgem-test-moving"

        FrameAnimation { id: frames; running: true }

        Repeater {
            model: 60
            Rectangle {
                required property int index
                x: (index * 97 + frames.elapsedTime * 200) % win.width
                y: index * 61 % win.height
                width: win.width / 8
                height: width
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.hsla(index / 60, 0.7, 0.5, 1) }
                    GradientStop { position: 1; color: "#ffffff" }
                }
            }
        }
    }
}
