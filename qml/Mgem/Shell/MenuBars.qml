// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Hyprland
import Mgem.Settings

/*! A menu bar on every screen. A click anywhere outside an open menu closes it. */
Scope {
    id: root

    required property Settings settings
    required property Modes modes

    /*! "About MGEM" was chosen. */
    signal aboutRequested
    /*! "Lock screen" was chosen. */
    signal lockRequested
    /*! "Log out" was chosen. */
    signal logoutRequested

    readonly property bool menuOpen: bars.instances.some(bar => bar.menuOpen)

    function closeMenus() {
        for (const bar of bars.instances)
            bar.closeMenus();
    }

    Status { id: computer }
    Layouts { id: keyboardLayouts }

    Variants {
        id: bars
        model: Quickshell.screens

        BarWindow {
            required property ShellScreen modelData
            screen: modelData
            settings: root.settings
            modes: root.modes
            status: computer
            layouts: keyboardLayouts
            onAboutRequested: root.aboutRequested()
            onLockRequested: root.lockRequested()
            onLogoutRequested: root.logoutRequested()
        }
    }

    // A sheet that cannot be seen, over the windows and under the open menu. A menu's
    // own grab would keep the pointer from the bar.
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property ShellScreen modelData
            screen: modelData
            visible: root.menuOpen
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Normal
            color: "transparent"
            WlrLayershell.namespace: "mgem-sheet"

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: root.closeMenus()
            }
        }
    }
}
