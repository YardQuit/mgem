// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Toolkit

/*! A box over the windows to start a program by typing a part of its name. */
Scope {
    id: launcher

    /*! The programs, as ProgramList has them. */
    property var programs: []
    /*! Whether the box is shown. */
    property bool shown: false

    /*! The program with this id is to be started. */
    signal started(id: string)

    // Made each time, so that it comes on the screen in use and with nothing typed.
    LazyLoader {
        active: launcher.shown

        PanelWindow {
            id: win

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.namespace: "mgem-launcher"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: launcher.shown = false
            }

            Shortcut { sequences: [StandardKey.Cancel]; onActivated: launcher.shown = false }

            LauncherBox {
                x: pixels.snap((parent.width - width) / 2)
                y: pixels.snap(parent.height / 6)
                width: Math.min(Theme.fontSize * 40, parent.width - 40)
                pixels: PixelGrid { ratio: win.devicePixelRatio }
                programs: launcher.programs
                onStarted: id => {
                    launcher.shown = false;
                    launcher.started(id);
                }
            }
        }
    }
}
