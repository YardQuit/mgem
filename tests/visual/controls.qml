//@ pragma AppId mgem-demo
// SPDX-License-Identifier: GPL-3.0-or-later
// Buttons and menus, for checking by eye. Right-click for a menu at the pointer.
import QtQuick
import Quickshell
import Mgem.Settings
import Mgem.Toolkit

ShellRoot {
    Settings {}

    FrameWindow {
        id: win
        title: "Buttons and menus"
        info: "Nothing chosen yet."
        implicitWidth: 760
        implicitHeight: 460
        onCloseRequested: Qt.quit()
        onClosed: Qt.quit()

        component Choice: MenuItem { onTriggered: win.info = "Chosen: " + text }

        MenuPopup {
            id: popup
            Choice { text: "Open"; keys: "Enter" }
            Choice { text: "New folder"; keys: "^N" }
            Choice { text: "Rename"; keys: "F2"; enabled: false }
            MenuItem { line: true }
            Choice { text: "Move to trash"; keys: "Del" }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onPressed: mouse => popup.openAt(this, mouse.x, mouse.y)
        }

        Row {
            x: 20
            y: 20
            spacing: 12

            Button { text: "Menu"; pixels: win.pixels; onClicked: popup.openUnder(this) }
            Button { text: "Cancel"; pixels: win.pixels; onClicked: win.info = "Cancelled." }
            Button { text: "Save"; primary: true; pixels: win.pixels; onClicked: win.info = "Saved." }
            Button {
                text: checked ? "On" : "Off"
                checked: true
                pixels: win.pixels
                onClicked: checked = !checked
            }
            Button { text: "Not now"; enabled: false; pixels: win.pixels }
            Button { text: "With focus"; focus: true; pixels: win.pixels }
        }

        component Panel: Menu {
            y: 80
            width: implicitWidth
            height: implicitHeight
            pixels: win.pixels
            current: 0
            Choice { text: "Desktop"; keys: "1"; checked: true }
            Choice { text: "Strip"; keys: "2" }
            Choice { text: "Grid"; keys: "3"; enabled: false }
            MenuItem { line: true }
            Choice { text: "Picture previews"; keys: "p"; checked: true }
        }

        Panel { x: 20; hanging: true }
        Panel { x: 290; current: 4 }
    }
}
