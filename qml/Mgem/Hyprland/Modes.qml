// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Mgem.Settings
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
    /*! Whether the window in use floats because the person wants it to, also where others are laid out. */
    readonly property bool floated: running && Rules.isFloated(Hyprland.activeToplevel?.lastIpcObject)
    /*! How the window in use has the full screen: "whole", "within" its frame, or empty. */
    readonly property string fullScreen: running ? Rules.fullScreen(Hyprland.activeToplevel?.lastIpcObject) : ""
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

    /*! Gives the windows in the strip on a workspace, by its name, the widths of its layout, or the same width. */
    function share(name: string) {
        if (running && /^\d+$/.test(name))
            Hyprland.dispatch(`function() mgem.share("${name}") end`);
    }

    /*! Floats the window in use in a strip or a grid, or lays it out again. */
    function toggleFloat() {
        if (running)
            Hyprland.dispatch("function() mgem.float() end");
    }

    /*! Gives the window in use the "whole" screen, or has its program take what is "within" its frame for that. */
    function toggleFullScreen(how: string) {
        if (running)
            Hyprland.dispatch(`function() mgem.fullscreen.${how === "whole" ? "whole" : "within"}() end`);
    }

    /*! Whether the windows of a strip can be given widths one by one, which takes mgem-frame. */
    function setsWidths(): bool {
        if (!running)
            return true;
        // Hyprland loads the plugin after it has first read the file that writes this, and tells of no change then.
        file.reload();
        return Rules.setsWidths(file.text());
    }

    /*! Ends the session. */
    function logOut() {
        // A session from before an update does not have the function yet.
        if (running)
            Hyprland.dispatch("function() if mgem.leave then mgem.leave() else hl.dispatch(hl.dsp.exit()) end end");
    }

    // Waits for the file: a second change while it is still being read would be missed.
    function read() {
        file.reload();
        known = Rules.read(file.text());
    }

    Connections {
        target: modes.running ? Hyprland : null
        function onRawEvent(event) {
            if (event.name === "custom" && event.data === "mgem-modes")
                modes.read();
            // The tags of a window are told only when asked for, and so is what its program knows of the screen.
            else if (event.name === "custom" && event.data === "mgem-window")
                Hyprland.refreshToplevels();
        }
    }

    Folders { id: folders }

    FileView {
        id: file
        path: modes.running
            ? folders.state + "/modes.json" : ""
        // Read before the first window is drawn, so that it opens in the right form.
        blockAllReads: true
        printErrors: false
        Component.onCompleted: modes.read()
    }
}
