// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "Listing.js" as Listing

/*!
    Reads a folder with GIO and reads it again when something in it changes. It
    works beside the window, so a slow drive never holds the window up.
*/
Scope {
    id: reader

    /*! The folder to read, as a URI. Nothing is read when it is empty, and there are no items then. */
    property string folder
    /*!
        Whether the folders in it are read too, and those in them. A change in these is noticed only with
        the next one in \l folder itself. It works for folders of this computer.
    */
    property bool deep: false
    /*! Whether hidden files are read too. */
    property bool hidden: false
    /*! Icons for folders with a purpose, by URI. */
    property var places: ({})

    /*! What is in the folder, as Listing.parse returns it. */
    property var items: []
    /*! Whether the folder has not been read yet. */
    property bool loading: true
    /*! Why the folder could not be read, or empty. */
    property string error: ""

    /*! The folder has been read, or could not be. Not sent when nothing has changed. */
    signal loaded

    property string seen: ""
    property Process job: null
    property bool again: false

    /*! Reads the folder again. What is shown stays until that is done. */
    function refresh() {
        // A folder that never rests would otherwise never be read to the end.
        if (job)
            again = true;
        else
            start();
    }

    function start() {
        again = false;
        if (folder === "")
            return;
        job = list.createObject(reader, { command: Listing.command(folder, hidden, deep) });
        job.running = true;
    }

    function restart() {
        loading = true;
        job?.destroy();
        job = null;
        if (folder === "") {
            seen = error = "";
            items = [];
        }
        start();
    }

    function take(code: int, output: string, message: string) {
        job.destroy();
        job = null;
        if (again)
            settle.start();
        // GIO's message ends with the reason: "gio: URI: Error ...: Permission denied".
        const problem = code === 0 ? "" : message.trim().replace(/^[^]*: /, "") || "Unknown error";
        if (!loading && output === seen && problem === error)
            return;
        seen = output;
        error = problem;
        items = Listing.parse(output, places);
        loading = false;
        loaded();
    }

    onFolderChanged: restart()
    onHiddenChanged: restart()

    Component {
        id: list

        Process {
            id: process
            property int left: 3
            property int code: 0

            function part() {
                if (--left === 0 && reader.job === process)
                    reader.take(code, out.text, err.text);
            }

            // GIO's messages are read, so they have to be in one language.
            environment: ({ LC_MESSAGES: "C", LANGUAGE: "" })
            stdout: StdioCollector { id: out; onStreamFinished: process.part() }
            stderr: StdioCollector { id: err; onStreamFinished: process.part() }
            onExited: code => {
                process.code = code;
                part();
            }
        }
    }

    Watcher {
        id: watch
        watching: ["gio", "monitor", "--dir=" + reader.folder]
        running: reader.folder !== "" && !reader.loading && reader.error === ""
        onNoticed: settle.start()
    }

    // The system allows each person a number of watches. Without one, look now and then.
    Timer {
        interval: 5000
        repeat: true
        running: reader.folder !== "" && !reader.loading && reader.error === "" && !watch.running
        onTriggered: reader.refresh()
    }

    // Many changes at once, such as a copy, lead to one reading per interval.
    Timer {
        id: settle
        interval: 400
        onTriggered: reader.refresh()
    }
}
