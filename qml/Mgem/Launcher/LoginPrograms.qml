// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.Toolkit

/*!
    The programs that start at login, and switching them. mgem-autostart reads and writes the files of the autostart
    folders. They are watched, so a program that adds itself is there at once.
*/
Scope {
    id: root

    /*! Whether they are read, and followed while this is true. */
    property bool whole: false
    /*! The installed programs. */
    required property ProgramList installed
    /*!
        The programs, each with its \c name, the file's, its \c title, its \c command, its \c icon and \c picture, as
        Icon takes them, whether it is \c on, in \c lost why it does not start all the same, or empty, and in
        \c portal what mgem-autostart says of a Flatpak's leave to run in the background. One that is the person's
        \c own can be changed and deleted, and has in \c line its command as it is typed, or nothing where it cannot
        be typed. Null until they are read.
    */
    property var found: null
    /*! The installed programs that do not start at login yet, in the form of the items of ProgramList. */
    readonly property var others: {
        const on = new Set((found ?? []).filter(one => one.on).map(one => one.name));
        return installed.items.filter(item => !on.has(item.value + ".desktop"));
    }
    /*! Whether a change is being made. */
    readonly property bool busy: change.running
    /*! Why something could not be read or changed, or empty. */
    property string trouble

    /*! A change that was asked for has been made, or, with \a why, has not or not wholly. */
    signal done(why: string)

    // What the helper said last, before the pictures are put beside it.
    property var told: null

    /*! Switches the program with this file \a name on or off. */
    function set(name: string, on: bool) {
        run([on ? "on" : "off", name]);
    }

    /*! Has the installed program with this \a id start at login. */
    function add(id: string) {
        run(["add", id]);
    }

    /*! Has a command, typed as in a terminal, start at login under a \a name. */
    function addCommand(name: string, line: string) {
        run(["add-command", name, line]);
    }

    /*!
        Gives a \a program of one's own, as it is in \l found, another \a name and command. One whose file has changed
        since is left.
    */
    function change(program: var, name: string, line: string) {
        run(["change", ...shownAs(program), name, line]);
    }

    /*! Deletes the file of a \a program of one's own, as it is in \l found. One that has changed since is left. */
    function remove(program: var) {
        run(["delete", ...shownAs(program)]);
    }

    function shownAs(program: var): var {
        return [program.name, program.title, program.line || program.command];
    }

    function run(words: var) {
        if (busy)
            return;
        trouble = "";
        change.exec(command(words));
    }

    // Through a shell, which says that the program is not there where this is all that would be said.
    function command(words: var): var {
        const script = '[ -x "$0" ] || { echo "This needs the package mgem-helpers." >&2; exit 127; }; '
            + 'exec "$0" "$@"';
        return ["sh", "-c", script, "/usr/libexec/mgem-autostart", ...words];
    }

    function read() {
        if (!whole)
            return;
        reader.running = false;
        reader.running = true;
    }

    onWholeChanged: read()
    onToldChanged: {
        pictures.wanted = [...new Set((told ?? []).map(one => one.icon).filter(icon => icon && !Drawings.has(icon)))];
        show();
    }

    function show() {
        found = told && told.map(one => {
            const drawn = Drawings.has(one.icon);
            return Object.assign({}, one, { icon: drawn ? one.icon : "application-x-executable",
                picture: drawn ? "" : pictures.found.get(one.icon) ?? "" });
        });
    }

    ProgramPictures { id: pictures; onFoundChanged: root.show() }

    Process {
        id: reader
        command: root.command(["list"])
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const said = JSON.parse(text);
                    // Those that the helper looks in, which are systemd's and may not be the login's.
                    if (String(said.folders) !== String(root.folders))
                        root.folders = said.folders;
                    root.told = said.programs;
                } catch (error) {
                    // It has failed and said why.
                }
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text.trim() !== "") root.trouble = Listing.shown(text.trim()) }
    }

    Process {
        id: change
        stderr: StdioCollector { onStreamFinished: if (text.trim() !== "") root.trouble = Listing.shown(text.trim()) }
        onExited: (code, status) => {
            // One that is killed says nothing of it.
            const failed = code !== 0 || status !== 0;
            if (failed && root.trouble === "")
                root.trouble = qsTr("It was cut off before it was done. See in the list what has changed.");
            root.done(failed ? root.trouble : "");
            root.read();
        }
    }

    // The autostart folders, the person's own first. Empty until they are read.
    property var folders: []
    onFoldersChanged: {
        // A watcher that runs does not take up another command.
        watch.running = false;
        watch.running = Qt.binding(() => root.whole && root.folders.length > 0);
    }

    Watcher {
        id: watch
        watching: ["gio", "monitor", ...root.folders.map(folder => "--dir=" + folder)]
        onNoticed: soon.restart()
    }

    // A file is written in more than one step.
    Timer { id: soon; interval: 100; onTriggered: root.read() }
}
