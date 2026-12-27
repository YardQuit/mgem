// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Mgem.Settings
import "ScreenRules.js" as Rules

/*! The connected screens, also those that are switched off. It follows as they come and go. */
Scope {
    id: list

    /*! The screens, as ScreenRules.connected returns them. */
    property var screens: []
    /*! What is wanted of the screens, by name, or null when the file with it has a mistake. */
    readonly property var saved: Rules.checked(file.text())
    readonly property alias path: file.path

    // Not all that is wanted makes Hyprland tell of something, such as another main screen.
    onSavedChanged: settle.restart()

    /*! Replaces what is wanted of the screens. */
    function save(text: string) {
        file.setText(text);
        file.reload();
    }

    /*! Returns the file as it is. */
    function text(): string {
        return file.text();
    }

    WatchedFile {
        id: file
        place: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/mgem/screens.json"
    }

    Process {
        id: monitors
        command: ["hyprctl", "monitors", "all", "-j"]
        running: true
        stdout: StdioCollector { onStreamFinished: list.screens = Rules.connected(text, list.saved) }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent) {
            if (["monitoraddedv2", "monitorremovedv2", "configreloaded"].includes(event.name))
                settle.restart();
        }
    }

    // A reload tells of several changes, and a reading may still be under way.
    Timer {
        id: settle
        interval: 200
        onTriggered: monitors.running ? restart() : monitors.running = true
    }
}
