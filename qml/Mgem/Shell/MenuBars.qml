// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Background
import Mgem.Hyprland
import Mgem.Layout
import Mgem.Menus
import Mgem.Notices
import Mgem.Power
import Mgem.Settings
import Mgem.Toolkit

/*! A menu bar on every screen. A click anywhere outside an open menu closes it. */
Scope {
    id: root

    required property Settings settings
    required property Modes modes
    required property LayoutUse layoutUse
    /*! The keys of the shortcuts, as Shortcuts has them \c spoken. */
    required property var keysOf
    required property NoticeKeeper notices
    /*! What can be done with the computer. */
    required property Computer computer
    /*! The drives, as Drives has them. */
    property var drives: []
    /*! What the desktop is doing with files, or empty. */
    property string doing
    /*! Whether the computer is kept awake. */
    property bool awake: false
    /*! Whether the computer is on its way to sleep. */
    property bool sleeping: false
    /*! Whether something else needs the keyboard alone. No menu opens then, and one that is open closes. */
    property bool quiet: false
    /*!
        Whether empty bars take the place of these. What applets have hung from them goes with them, as
        Hyprland draws that over every other window, and nothing more can be hung from them.
    */
    property bool hidden: false

    /*! "About MGEM" was chosen. */
    signal aboutRequested
    /*! "Start a program" was chosen. */
    signal launcherRequested
    /*! The widths in the strip on a \a workspace are to be saved as a layout. */
    signal layoutSaveRequested(workspace: string)
    /*! "Lock screen" was chosen. */
    signal lockRequested
    signal sizeRequested
    /*! "Log out" was chosen. */
    signal logoutRequested
    /*! "Suspend", "Restart" or "Shut down" was chosen: \a what is "suspend", "reboot" or "poweroff". */
    signal powerRequested(what: string)
    /*! The text of \l doing was clicked. */
    signal doingClicked
    /*! The computer is to be kept awake, or no longer. */
    signal awakeRequested(on: bool)
    /*! Drives, some of \l drives, are to be let go. */
    signal ejectRequested(drives: var)

    readonly property bool menuOpen: bars.instances.some(bar => bar.menuOpen)

    function closeMenus() {
        for (const bar of bars.instances)
            bar.closeMenus();
    }

    /*!
        What the key for the menus does: closes the menus, or opens the first one of the bar on the screen named
        \a screen, unless that bar is hidden or something else needs the keyboard alone.
    */
    function toggleMenus(screen: string) {
        if (menuOpen)
            closeMenus();
        else
            bars.instances.find(bar => bar.screen.name === screen && bar.visible)?.openByKey();
    }

    Status { id: readings; values: root.settings.values; sleeping: root.sleeping }
    Layouts { id: keyboardLayouts }
    Recording { id: screenRecording }
    Sharing { id: screenSharing }
    BackgroundPrograms { id: backgroundPrograms; values: root.settings.values }
    MenuListener {
        id: listener
        open: root.menuOpen
        hovered: bars.instances.some(bar => bar.hovered)
    }

    Variants {
        id: bars
        model: Quickshell.screens

        BarWindow {
            required property ShellScreen modelData
            screen: modelData
            visible: !root.hidden
            settings: root.settings
            modes: root.modes
            layoutUse: root.layoutUse
            onLayoutSaveRequested: workspace => root.layoutSaveRequested(workspace)
            keysOf: root.keysOf
            programs: listener
            status: readings
            layouts: keyboardLayouts
            recording: screenRecording
            sharing: screenSharing
            onCloseRequested: root.closeMenus()
            onAboutRequested: root.aboutRequested()
            onLauncherRequested: root.launcherRequested()
            onLockRequested: root.lockRequested()
            onSizeRequested: root.sizeRequested()
            onLogoutRequested: root.logoutRequested()
            computer: root.computer
            onPowerRequested: what => root.powerRequested(what)
            doing: root.doing
            awake: root.awake
            quiet: root.quiet
            onDoingClicked: root.doingClicked()
            onAwakeRequested: on => root.awakeRequested(on)
            background: backgroundPrograms
            notices: root.notices
            drives: root.drives
            onEjectRequested: drives => root.ejectRequested(drives)
        }
    }

    // Keeps the room of the bars while they are hidden, so that no window changes its size.
    Variants {
        model: root.hidden ? Quickshell.screens : []

        PanelWindow {
            id: room
            required property ShellScreen modelData
            screen: modelData
            anchors { top: true; left: true; right: true }
            implicitHeight: empty.implicitHeight
            color: "transparent"
            WlrLayershell.namespace: "mgem-bar-room"

            MenuBar {
                id: empty
                anchors.fill: parent
                pixels: PixelGrid { ratio: room.devicePixelRatio }
            }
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
