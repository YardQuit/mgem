// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Mgem.Hyprland
import Mgem.Toolkit

/*!
    Shows the windows that someone steps through with a key held, over all windows of the screen in use. It only shows
    them: hyprland/switching.lua hears the keys, and goes to the window also when nothing can be shown.
*/
Scope {
    id: stepper

    /*! Whether nothing may be shown over the windows now, such as while a password is asked for. */
    property bool quiet: false

    /*! All windows, not only while someone steps. */
    readonly property alias list: list

    property bool stepping: false
    property var windows: []
    property int at: -1

    WindowList {
        id: list
        followsSteps: true
        onSteps: (windows, at) => {
            // Someone who knows where they go is not to see it flash by.
            if (!stepper.stepping)
                soon.restart();
            stepper.stepping = true;
            stepper.windows = windows;
            stepper.at = at;
        }
        onStepped: stepper.stepping = false
    }

    Timer { id: soon; interval: 150 }

    LazyLoader {
        active: stepper.stepping && !soon.running && !stepper.quiet

        PanelWindow {
            id: win

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            mask: Region {}
            WlrLayershell.namespace: "mgem-stepper"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            RectangularShadow {
                anchors.fill: menu
                radius: Theme.corner
                offset.y: 8
                blur: 20
                color: Qt.rgba(0, 0, 0, Theme.shadow)
            }

            Menu {
                id: menu
                objectName: "windows"
                x: pixels.snap((parent.width - width) / 2)
                y: pixels.snap((parent.height - height) / 2)
                width: implicitWidth
                height: Math.min(implicitHeight, pixels.snap(parent.height * 0.8))
                minimumWidth: Math.min(maximumWidth, Theme.fontSize * 24)
                maximumWidth: Math.min(parent.width - 40, Theme.fontSize * 48)
                pixels: PixelGrid { ratio: win.devicePixelRatio }
                items: lines.items

                // The lines are made one after another, and each forgets the one that was marked.
                function mark() {
                    current = stepper.at;
                    if (current >= 0 && current < items.length)
                        show(current);
                }
                onHeightChanged: mark()
                onItemsChanged: Qt.callLater(mark)
                Component.onCompleted: mark()
            }

            Connections {
                target: stepper
                function onAtChanged() { menu.mark(); }
            }

            WindowLines {
                id: lines
                windows: list
                lines: stepper.windows.map(window => Object.assign({ keys: list.nameOf(window.workspace) }, window))
            }
        }
    }
}
