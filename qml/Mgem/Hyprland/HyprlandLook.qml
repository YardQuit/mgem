// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Settings
import "Config.js" as Config

/*!
    Keeps Hyprland's look in step with the settings. The look is kept in a file,
    so that the next session starts with it.
*/
Scope {
    id: look

    /*! The settings and the theme, from Settings. */
    required property var values
    required property var colours

    GeneratedFile {
        name: "hyprland-look.lua"
        text: Config.look(look.values, look.colours)
        onWritten: apply.running = true
    }

    Process {
        id: apply
        command: ["hyprctl", "reload", "config-only"]
    }
}
