// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Mgem.Settings
import "ShortcutRules.js" as Rules

/*! Gives Hyprland the shortcuts that are saved, in mgem-shell. They are kept in a file for the next session. */
Scope {
    id: shortcuts

    property var saved: Rules.read("")
    /*! Whether the file could be read once. Until then Hyprland keeps the keys that it has. */
    property bool known: false
    /*! The first key of each thing to do, as it is shown to people, by its name, or by the command for one's own. */
    readonly property var spoken: {
        const found = {};
        for (const one of saved.own)
            found[one.command] = found[one.command] || Rules.spoken(one.keys[0] ?? "");
        for (const name of Object.keys(Rules.usual))
            found[name] = Rules.spoken((saved.keys[name] ?? Rules.usual[name])[0] ?? "");
        return found;
    }

    /*! The key for light or dark mode was pressed. */
    signal darkPressed
    /*! The key for the menus was pressed, with the screen named \a screen in use. */
    signal menusPressed(screen: string)

    // hyprland/mgem.lua says it only where the menus may open or close.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "custom" && event.data.startsWith("mgem-menus "))
                shortcuts.menusPressed(event.data.slice(11));
        }
    }

    GlobalShortcut { appid: "mgem"; name: "dark"; onPressed: shortcuts.darkPressed() }

    function read() {
        const found = Rules.read(file.text());
        if (found.broken)
            console.warn(file.path + " is not valid JSON and is not used.");
        else {
            saved = found;
            known = true;
        }
    }

    Component.onCompleted: read()

    Folders { id: folders }

    WatchedFile {
        id: file
        place: folders.config + "/shortcuts.json"
        onChanged: shortcuts.read()
    }

    LazyLoader {
        active: shortcuts.known

        GeneratedFile {
            name: "hyprland-keys.lua"
            text: Rules.lua(shortcuts.saved)
            onWritten: apply.running = true
        }
    }

    Process {
        id: apply
        command: ["hyprctl", "reload", "config-only"]
    }
}
