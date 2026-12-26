// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Mgem.Toolkit
import "Modes.js" as Rules

/*!
    How the window of this program is to look in the mode of the workspace it is on.
    For a program with one window.
*/
Scope {
    id: windowMode

    /*! The settings, as Look.settings returns them. */
    required property var values

    /*! "desktop", "strip" or "grid". */
    readonly property string mode: modes.of(own?.workspace?.name ?? modes.workspace)
    /*! How much of the frame is shown, a value of Frame.Form. */
    readonly property int form: Rules.isClean(mode, values) ? Frame.Clean
        : ({ desktop: Frame.Full, strip: Frame.Slim, grid: Frame.Thin })[mode]
    /*! Radius of the corners. */
    readonly property real corner: Rules.corner(mode, values)

    // Until the window is open, it is taken to open on the workspace in use.
    readonly property var own: modes.running
        ? Hyprland.toplevels.values.find(window => window.lastIpcObject?.pid === Quickshell.processId) ?? null : null

    Modes { id: modes }

    Connections {
        target: modes.running ? Hyprland : null
        function onRawEvent(event) {
            // A window's process is told only when asked for.
            if (event.name === "openwindow" && !windowMode.own)
                Hyprland.refreshToplevels();
        }
    }
}
