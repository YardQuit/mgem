// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "StackRules.js" as Rules

/*! The workspaces that remember a stack whose last window has closed. hyprland/stacks.lua keeps them. */
Scope {
    id: kept

    /*!
        What each of them remembers, by the name of the workspace: the place on the screens where the stack floats, a
        rectangle, or null where it is laid out.
    */
    property var places: ({})

    // Hyprland's part tells of each change, but not of what was there before this was.
    function look() {
        Hyprland.dispatch("function() mgem.stacks.tell() end");
    }

    // The first answer can come before this hears Hyprland's events.
    Timer {
        id: first
        property int left: 10
        interval: 200
        repeat: true
        triggeredOnStart: true
        running: left > 0
        onTriggered: {
            left--;
            kept.look();
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            // The setting may have been switched off, and in another mode a stack stands elsewhere. Without a stack
            // nothing is asked, as Hyprland's messages about mistakes in its settings go with any command from outside.
            if (event.name === "configreloaded" || event.name === "custom" && event.data === "mgem-modes") {
                if (Object.keys(kept.places).length > 0)
                    kept.look();
            } else if (event.name === "custom" && event.data.split(" ")[0] === "mgem-kept-stacks") {
                first.left = 0;
                kept.places = Rules.places(event.data);
            }
        }
    }
}
