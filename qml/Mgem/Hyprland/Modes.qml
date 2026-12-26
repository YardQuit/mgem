// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "Modes.js" as Rules

/*!
    The modes of the workspaces: "desktop", "strip" and "grid". Hyprland keeps them,
    in hyprland/modes.lua, and this follows. In another desktop's session everything
    is a desktop.
*/
Scope {
    id: modes

    /*! Whether this is an MGEM session. */
    readonly property bool running: (Quickshell.env("XDG_CURRENT_DESKTOP") ?? "").split(":").includes("MGEM")
    /*! The name of the workspace in use, or empty while it is not known. */
    readonly property string workspace: running ? Hyprland.focusedWorkspace?.name ?? "" : ""
    /*! The mode of the workspace in use. */
    readonly property string current: of(workspace)
    property var known: ({})

    /*! Returns the mode of a workspace, by its name. */
    function of(name: string): string {
        return known[name] ?? (running && name !== "" ? "grid" : "desktop");
    }

    /*! Gives a workspace another mode, by its name. */
    function set(mode: string, name: string) {
        if (running && Rules.isMode(mode) && /^\d+$/.test(name))
            Hyprland.dispatch(`function() mgem.set("${mode}", "${name}") end`);
    }

    /*! Ends the session. */
    function logOut() {
        if (running)
            Hyprland.dispatch("hl.dsp.exit()");
    }

    Connections {
        target: modes.running ? Hyprland : null
        function onRawEvent(event) {
            if (event.name === "custom" && event.data === "mgem-modes")
                file.reload();
        }
    }

    FileView {
        id: file
        path: modes.running
            ? (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/mgem/modes.json" : ""
        // Read before the first window is drawn, so that it opens in the right form.
        blockLoading: true
        printErrors: false
        onTextChanged: modes.known = Rules.read(text())
        Component.onCompleted: modes.known = Rules.read(text())
    }
}
