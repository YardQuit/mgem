// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "Modes.js" as ModeRules

/*! The numbered workspaces of a screen, and what can be done with them. */
Scope {
    id: workspaces

    required property ShellScreen screen

    /*! The name of the workspace the screen shows, or empty while it is not known. */
    readonly property string active: monitor?.activeWorkspace?.name ?? ""
    /*! The workspaces in order, each with its \c name and whether it is \c active. */
    readonly property var list: Hyprland.workspaces.values
        .filter(workspace => workspace.id > 0 && workspace.monitor === monitor)
        .sort((a, b) => a.id - b.id)
        .map(workspace => ({ name: workspace.name, active: workspace.name === active }))
    /*! Whether there is a window on the workspace the screen shows. */
    readonly property bool hasWindow: (monitor?.activeWorkspace?.toplevels.values.length ?? 0) > 0

    /*! Whether there is none, or none but dialogs and MGEM's small programs, so that a layout can start its programs. */
    readonly property bool free: (monitor?.activeWorkspace?.toplevels.values ?? [])
        .every(window => ModeRules.isAside(window.lastIpcObject))

    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen)

    /*! Shows a workspace. */
    function go(name: string) {
        Hyprland.workspaces.values.find(workspace => workspace.name === name)?.activate();
    }

    /*! Tells whether the desktop of this screen has the keyboard. A window that opens then gets it. */
    function setDesktopUsed(used: bool) {
        Hyprland.dispatch(`function() mgem.desktop_used = ${used ? `"${screen.name}"` : false} end`);
    }

    /*! Tells that the desktop was clicked. The programs that a layout is starting then leave the keyboard there. */
    function desktopClicked() {
        Hyprland.dispatch("function() mgem.desktop_clicked() end");
    }

    /*! Asks the window in use to close. */
    function closeWindow() {
        Hyprland.dispatch("hl.dsp.window.close()");
    }
}
