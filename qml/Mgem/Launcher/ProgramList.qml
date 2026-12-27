// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.Toolkit

/*! The programs that are installed and have a .desktop file, for whatever shows or starts them. */
Scope {
    id: list

    /*!
        The programs by name, in the form that FileGrid and PickList have their items. The \c value
        is the id of the .desktop file.
    */
    property var items: []

    /*! Starts the program with this id, in a terminal if it needs one. Returns whether there is one. */
    function start(id: string): bool {
        const entry = DesktopEntries.applications.values.find(entry => entry.id === id);
        if (!entry)
            return false;
        const command = Array.from(entry.command);
        Quickshell.execDetached({
            command: ["sh", script("start.sh"), ...(entry.runInTerminal ? ["kitty", "--"] : []), ...command],
            workingDirectory: entry.workingDirectory
        });
        return true;
    }

    function script(name: string): string {
        return Listing.pathOf(Qt.resolvedUrl(name).toString());
    }

    // An icon given by its path is shown only if that is one of \a files.
    function item(entry: var, files: var): var {
        const drawn = Drawings.has(entry.icon), path = entry.icon.startsWith("/");
        return {
            uri: "program:" + entry.id, value: entry.id, name: Listing.shown(entry.name), key: entry.name.toLowerCase(), detail: Listing.shown(entry.genericName || entry.comment),
            words: [entry.comment, ...entry.keywords].join(" "), folder: false, emblem: "",
            icon: drawn ? entry.icon : "application-x-executable",
            picture: drawn || !entry.icon || path && !files.has(entry.icon) ? "" : path ? Listing.uriOf(entry.icon) : Quickshell.iconPath(entry.icon, true)
        };
    }

    // Many change at once when a package is installed.
    Timer { id: soon; interval: 300; running: true; onTriggered: reader.running = true }
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            soon.restart();
        }
    }

    Process {
        id: reader
        command: ["bash", list.script("entries.sh")]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                const told = word => new Set(lines.filter(line => line.startsWith(word + " ")).map(line => line.slice(word.length + 1)));
                const hidden = told("hide"), files = told("icon");
                list.items = Listing.sorted(DesktopEntries.applications.values
                    .filter(entry => entry.name && entry.command.length > 0 && !hidden.has(entry.id))
                    .map(entry => list.item(entry, files)), "name");
            }
        }
    }
}
