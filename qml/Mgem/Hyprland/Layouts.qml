// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "Layouts.js" as Rules

/*! The keyboard layout in use. */
Scope {
    id: layouts

    /*! A short text for it, such as "SE", or empty when there is only one layout. */
    readonly property string text: found?.text ?? ""

    property var found: null
    property string last: ""

    /*! Goes to the next layout. */
    function next() {
        if (found)
            Quickshell.execDetached(["hyprctl", "switchxkblayout", found.name, "next"]);
    }

    Process {
        id: devices
        command: ["hyprctl", "devices", "-j"]
        running: true
        stdout: StdioCollector { onStreamFinished: layouts.found = Rules.inUse(text, layouts.last) }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent) {
            if (event.name === "activelayout")
                layouts.last = Rules.keyboardOf(event.data);
            else if (event.name !== "configreloaded")
                return;
            settle.restart();
        }
    }

    // One switch is told of for each keyboard, and a reading may still be under way.
    Timer {
        id: settle
        interval: 50
        onTriggered: devices.running ? restart() : devices.running = true
    }
}
