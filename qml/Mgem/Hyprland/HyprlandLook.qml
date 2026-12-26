// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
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

    readonly property string text: Config.look(values, colours)

    function write() {
        if (file.text() !== text)
            file.setText(text);
    }

    // Settings and theme change together, and are written once.
    onTextChanged: Qt.callLater(write)
    Component.onCompleted: write()

    FileView {
        id: file
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/mgem/hyprland-look.lua"
        blockAllReads: true
        printErrors: false
        onSaved: apply.running = true
        onSaveFailed: console.warn("Cannot write " + path + ".")
    }

    Process {
        id: apply
        command: ["hyprctl", "reload", "config-only"]
    }
}
