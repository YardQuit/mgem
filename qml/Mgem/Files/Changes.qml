// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Toolkit
import "Listing.js" as Listing

/*!
    Renames, moves, copies and throws away files, one thing after the other and beside the
    window. change.sh does the work and never writes over anything.
*/
Scope {
    id: changes

    /*! Whether something is being done or waits for its turn. */
    readonly property bool busy: current !== null
    /*! What is being done, for a line in the window, or empty. */
    readonly property string doing: current?.doing ?? ""

    /*! Something was not done. \a reason is a sentence. */
    signal told(reason: string)
    /*! A file or folder has this new URI. */
    signal made(uri: string)
    /*! A change is over, whether it came about or not. */
    signal done

    property var current: null
    property var waiting: []

    /*! Asks for a new name for an item, as Listing.parse returns it. */
    function rename(item: var) {
        naming.item = item;
        naming.title = qsTr("Rename");
        naming.text = qsTr("New name for %1:").arg(Listing.shown(item.name));
        naming.answer = qsTr("Rename");
        naming.askFor(item.name, Listing.stemLength(item));
    }

    /*! Asks for a name and makes a folder in \a folder. */
    function newFolder(folder: string) {
        naming.item = null;
        naming.folder = folder;
        naming.title = qsTr("New folder");
        naming.text = qsTr("Name of the folder:");
        naming.answer = qsTr("Make");
        naming.askFor(qsTr("New folder"), 99);
    }

    /*! Moves files to the trash. */
    function trash(uris: var) {
        start(["trash", ...uris], "");
    }

    /*! Puts a file of the trash back where it was. */
    function restore(uri: string) {
        start(["restore", uri], "");
    }

    /*! Empties the trash, after a question. */
    function emptyTrash() {
        emptying.visible = true;
    }

    /*!
        Brings files that were dropped to a folder, or to the trash. On the same drive they are
        moved, and to another one copied; with \a copy they are copied in any case.
    */
    function bring(uris: var, folder: string, copy: bool) {
        if (uris.length === 0)
            told(qsTr("Only files on this computer and its drives can be put here."));
        else if (uris.join().length > 100000)
            // The system allows a program no more.
            told(qsTr("These are too many files at once. Drag the folder they are in."));
        else if (folder.startsWith("trash:") && copy)
            throwing.ask(uris);
        else if (folder.startsWith("trash:"))
            trash(uris);
        else
            start([copy ? "copy" : "bring", folder, ...uris], qsTr("Copying..."));
    }

    function start(work: var, doing: string) {
        waiting = waiting.concat({ work: work, doing: doing });
        next();
    }

    function next() {
        if (current !== null || waiting.length === 0)
            return;
        current = waiting[0];
        waiting = waiting.slice(1);
        job.left = 3;
        job.exec(["bash", Listing.pathOf(Qt.resolvedUrl("change.sh").toString()), ...current.work]);
    }

    Process {
        id: job
        property int left: 0
        property int code: 0

        // Its words can come after its end.
        function part() {
            if (--left > 0)
                return;
            const uris = names.text.trim().split("\n").filter(uri => uri !== "");
            const reason = errors.text.trim().split("\n").pop();
            changes.current = null;
            if (uris.length > 0)
                changes.made(uris[uris.length - 1]);
            changes.done();
            if (code !== 0)
                changes.told(qsTr("Not done: %1.").arg(reason || qsTr("it was broken off")));
            changes.next();
        }

        stdout: StdioCollector { id: names; onStreamFinished: job.part() }
        stderr: StdioCollector { id: errors; onStreamFinished: job.part() }
        onExited: code => {
            job.code = code;
            part();
        }
    }

    Question {
        id: naming
        property var item: null
        property string folder
        typing: true
        onAnswered: {
            if (item === null)
                changes.start(["folder", folder, entry], "");
            else if (entry !== item.name)
                changes.start(["rename", item.uri, entry], "");
        }
    }

    Question {
        id: throwing
        property var uris: []
        function ask(files: var) {
            uris = files;
            visible = true;
        }
        title: qsTr("Move to Trash")
        text: qsTr("Move these to the trash?") + "\n\n" + uris.slice(0, 4).map(uri => Listing.shown(Listing.pathOf(uri) || uri)).join("\n")
            + (uris.length > 4 ? "\n" + qsTr("and %1 more").arg(uris.length - 4) : "")
        answer: qsTr("Move")
        onAnswered: changes.trash(uris)
    }

    Question {
        id: emptying
        title: qsTr("Empty Trash")
        text: qsTr("Empty the trash now? What is in it is gone for good.")
        answer: qsTr("Empty")
        onAnswered: changes.start(["empty"], qsTr("Emptying the trash..."))
    }
}
