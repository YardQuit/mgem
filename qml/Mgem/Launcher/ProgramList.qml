// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.Toolkit
import "ProgramRules.js" as ProgramRules

/*! The programs that are installed and have a .desktop file, for whatever shows or starts them. */
Scope {
    id: list

    /*!
        The programs by name, in the form that FileGrid and PickList have their items. The \c value
        is the id of the .desktop file, \c takes and \c single are what ProgramRules says of it, and
        \c emulator is whether it is a terminal that can be the usual one.
    */
    property var items: []
    /*! Whether the programs have been read. */
    property bool loaded: false

    /*!
        Starts the program with this id, in the usual terminal if it needs one, with the files \a uris if there are any.
        Returns whether there is such a program and it takes files, if there are any.
    */
    function start(id: string, uris: var): bool {
        const entry = DesktopEntries.applications.values.find(entry => entry.id === id);
        if (!entry)
            return false;
        const commands = ProgramRules.commands(entry.execString, uris ?? [], entry.name, entry.icon);
        for (const command of commands) {
            Quickshell.execDetached({
                command: ["bash", script("start.sh"), ...(entry.runInTerminal ? ["mgem", "terminal", "--"] : []), ...command],
                workingDirectory: entry.workingDirectory
            });
        }
        return commands.length > 0;
    }

    function script(name: string): string {
        return Listing.pathOf(Qt.resolvedUrl(name).toString());
    }

    // An icon given by its path is shown only if that is one of \a files.
    function item(entry: var, files: var, terminals: var): var {
        const drawn = Drawings.has(entry.icon), path = entry.icon.startsWith("/");
        return {
            uri: "program:" + entry.id, value: entry.id, name: Listing.shown(entry.name), key: entry.name.toLowerCase(), detail: Listing.shown(entry.genericName || entry.comment),
            words: [entry.comment, ...entry.keywords].join(" "), folder: false, emblem: "",
            takes: ProgramRules.takes(entry.execString), single: ProgramRules.single(entry.execString), emulator: terminals.has(entry.id),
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
                const hidden = told("hide"), files = told("icon"), terminals = told("terminal");
                list.items = Listing.sorted(DesktopEntries.applications.values
                    .filter(entry => entry.name && ProgramRules.words(entry.execString).length > 0 && !hidden.has(entry.id))
                    .map(entry => list.item(entry, files, terminals)), "name");
                list.loaded = true;
            }
        }
    }
}
