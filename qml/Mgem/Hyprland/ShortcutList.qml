// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Mgem.Settings
import "ShortcutRules.js" as Rules

/*! All shortcuts that Hyprland has, to show and change them. mgem-shell hands a change on. */
Scope {
    id: list

    /*! What is saved, as ShortcutRules.read returns it. */
    property var saved: Rules.read(file.text())
    /*! The shortcuts, as ShortcutRules.all returns them. */
    readonly property var items: Rules.all(saved, binds)
    property string binds: "[]"

    /*! Reads the file again, which may have been changed a moment ago. */
    function refresh() {
        file.reload();
        saved = Rules.read(file.text());
    }

    /*! Saves the shortcuts, in the form of \l saved. Returns why it cannot, or an empty text. */
    function save(wanted: var): string {
        file.reload();
        if (Rules.read(file.text()).broken)
            return qsTr("%1 has a mistake in it and is left as it is.").arg(file.path);
        file.setText(Rules.written(wanted));
        file.reload();
        saved = Rules.read(file.text());
        return "";
    }

    WatchedFile {
        id: file
        place: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/mgem/shortcuts.json"
        onChanged: list.saved = Rules.read(text())
    }

    Process {
        id: reader
        command: ["hyprctl", "-j", "binds"]
        running: true
        stdout: StdioCollector { onStreamFinished: list.binds = text }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent) {
            if (event.name === "configreloaded")
                settle.restart();
        }
    }

    // A reading may still be under way.
    Timer {
        id: settle
        interval: 100
        onTriggered: reader.running ? restart() : reader.running = true
    }
}
