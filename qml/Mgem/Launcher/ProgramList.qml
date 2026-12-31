// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit
import "ProgramRules.js" as ProgramRules

/*! The programs that are installed and have a .desktop file, for whatever shows or starts them. */
Scope {
    id: list

    /*!
        The programs by name, in the form that FileGrid and PickList have their items. The \c value
        is the id of the .desktop file, \c category is its own, as ProgramGroups.category says,
        \c takes and \c single are what ProgramRules says of it, and
        \c emulator is whether it is a terminal that can be the usual one. The \c picture of one comes when it has been
        read, and a binding that uses it follows.
    */
    property var items: []
    /*! Whether the programs have been read. */
    property bool loaded: false
    /*! Whether the pictures are read too. */
    property bool pictured: true
    onPicturedChanged: picture()

    /*!
        Starts the program with this id, in the usual terminal if it needs one, with the files \a uris if there are any,
        and with what \a environment has besides the usual. Returns whether there is such a program and it takes files,
        if there are any.
    */
    function start(id: string, uris: var, environment: var): bool {
        const entry = DesktopEntries.applications.values.find(entry => entry.id === id);
        if (!entry)
            return false;
        const commands = ProgramRules.commands(entry.execString, uris ?? [], entry.name, entry.icon);
        for (const command of commands) {
            Quickshell.execDetached({
                command: ["bash", script("start.sh"), ...(entry.runInTerminal ? ["mgem", "terminal", "--"] : []), ...command],
                environment: environment ?? {},
                workingDirectory: entry.workingDirectory
            });
        }
        return commands.length > 0;
    }

    /*!
        Returns what is known of the program with this id, in the form of \l items, or null when it cannot be started.
        One that is not listed, as its file says, is known too.
    */
    function known(id: string): var {
        const listed = items.find(item => item.value === id);
        const entry = listed ? null : entries().find(entry => entry.id === id);
        return entry ? item(entry, new Set()) : listed ?? null;
    }

    /*! Returns the classes that the windows of the program with this id can have. */
    function classesOf(id: string): var {
        const own = DesktopEntries.applications.values.find(entry => entry.id === id)?.startupClass;
        return own ? [id, own] : [id];
    }

    /*! Returns the id of the listed program whose windows have this class, or an empty text if that is not certain. */
    function idOf(windowClass: string): string {
        const isIt = one => one.toLowerCase() === windowClass.toLowerCase();
        const found = items.filter(item => classesOf(item.value).some(isIt));
        return (found.length === 1 ? found[0] : found.find(item => isIt(item.value)))?.value ?? "";
    }

    function script(name: string): string {
        return Listing.pathOf(Qt.resolvedUrl(name).toString());
    }

    function item(entry: var, terminals: var): var {
        const icon = entry.icon, drawn = Drawings.has(icon);
        return {
            uri: "program:" + entry.id, value: entry.id, name: Listing.shown(entry.name), key: entry.name.toLowerCase(), detail: Listing.shown(entry.genericName || entry.comment),
            words: [entry.comment, ...entry.keywords].join(" "), folder: false, emblem: "",
            category: ProgramGroups.category(entry.categories),
            takes: ProgramRules.takes(entry.execString), single: ProgramRules.single(entry.execString), emulator: terminals.has(entry.id),
            icon: drawn ? icon : "application-x-executable",
            get picture() { return drawn ? "" : pictures.found.get(icon) ?? ""; }
        };
    }

    // Those that can be started, by name, so that the pictures of those at the top come first.
    function entries(): var {
        return DesktopEntries.applications.values.filter(entry => entry.name && ProgramRules.words(entry.execString).length > 0)
            .sort((one, other) => one.name.toLowerCase().localeCompare(other.name.toLowerCase()) || (one.id < other.id ? -1 : 1));
    }

    ProgramPictures { id: pictures }

    function picture() {
        if (pictured)
            pictures.wanted = [...new Set(entries().map(entry => entry.icon).filter(icon => icon && !Drawings.has(icon)))];
    }

    // Many change at once when a package is installed.
    Timer {
        id: soon
        interval: 300
        running: true
        onTriggered: {
            reader.running = true;
            list.picture();
        }
    }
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
                const hidden = told("hide"), terminals = told("terminal");
                list.items = list.entries().filter(entry => !hidden.has(entry.id)).map(entry => list.item(entry, terminals));
                list.loaded = true;
            }
        }
    }
}
