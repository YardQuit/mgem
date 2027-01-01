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
    readonly property bool busy: current !== null || waiting.length > 0
    /*! What is being done, for a line in the window, or empty. */
    readonly property string doing: !current ? "" : current.doing + (copying && job.percent > 0 ? " " + job.percent + " %" : "")
    /*! Whether files are being copied, which \l stop ends. */
    readonly property bool copying: current !== null && ["copy", "bring"].includes(current.work[0])

    /*! The window that its questions belong to, or null on the desktop. */
    property var parentWindow: null

    /*! Something is about to be done to files, or with them. */
    signal acted
    /*! Something was not done. \a reason is a sentence. */
    signal told(reason: string)
    /*! Something was done that cannot be seen. \a text is a sentence. */
    signal noted(text: string)
    /*! A change was taken back. \a text is a sentence. */
    signal undone(text: string)
    /*! Files or folders have these new URIs. */
    signal made(uris: var)
    /*! A change is over, whether it came about or not. */
    signal done

    /*! Whether a name is asked for. */
    readonly property alias asking: naming.visible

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
        if (fits(uris))
            start(["trash", ...uris], "");
    }

    /*! Puts files of the trash back where they were. */
    function restore(uris: var) {
        if (fits(uris))
            start(["restore", ...uris], "");
    }

    /*! Empties the trash, after a question. */
    function emptyTrash() {
        emptying.visible = true;
    }

    /*!
        Brings files that were dropped to a folder, or to the trash. On the same drive they are
        moved, and to another one copied; with \a copy they are copied in any case.

        When \a folder is the top of a drive that may be taken out, \a drive has its \c uuid and
        \c over, a function. It is called when nothing more is done with the drive, with whether
        files have come to it. \l made is not emitted then.
    */
    function bring(uris: var, folder: string, copy: bool, drive = null) {
        if (!carry(uris, folder, copy, false, drive))
            drive?.over(false);
    }

    // With \a cut the files are those that were cut, which is over once they are moved. Returns
    // whether it was taken on.
    function carry(uris: var, folder: string, copy: bool, cut: bool, drive = null): bool {
        if (uris.length === 0)
            told(qsTr("Only files on this computer and its drives can be put here."));
        if (uris.length === 0 || !fits(uris))
            return false;
        if (folder.startsWith("trash:") && copy)
            throwing.ask(uris);
        else if (folder.startsWith("trash:"))
            trash(uris);
        else
            start([copy ? "copy" : "bring", folder, ...uris], qsTr("Copying..."), cut, drive);
        return true;
    }

    /*! Offers files on the clipboard. When they are \a cut, \l paste moves them. */
    function copy(uris: var, cut: bool) {
        if (!fits(uris))
            return;
        acted();
        // It stays after the window, so that they can still be pasted.
        Quickshell.execDetached(["bash", clipboard.script, cut ? "cut" : "copy", ...uris]);
        const what = uris.length === 1 ? Listing.shown(Listing.nameOf(uris[0])) : qsTr("%1 items").arg(uris.length);
        noted(cut ? qsTr("%1: to be moved with Paste.").arg(what) : qsTr("%1: copied to the clipboard.").arg(what));
    }

    /*! Brings the files on the clipboard to \a folder. What another program offers is copied. */
    function paste(folder: string) {
        start(["paste", folder], "");
    }

    /*! Takes back the last change that was made in this login session, in whichever window. */
    function undo() {
        start(["undo"], "");
    }

    function undoneText(what: string): string {
        return {
            rename: qsTr("The old name is back."), move: qsTr("What was moved is back in its place."),
            folder: qsTr("The new folder is gone again."), copy: qsTr("The copy is in the trash."),
            trash: qsTr("What was thrown away is back.")
        }[what] ?? "";
    }

    /*! Takes away what copies have left that were killed, as when the power went. */
    function tidy() {
        start(["tidy"], "");
    }

    /*! Stops copying. What was copied in part is taken away again; whole files stay. */
    function stop() {
        if (!copying || current.stopped)
            return;
        current.stopped = true;
        job.signal(15);
    }

    // The system allows a program no more.
    function fits(uris: var): bool {
        const few = uris.join().length <= 100000;
        if (!few)
            told(qsTr("These are too many files at once. Take the folder they are in."));
        return few;
    }

    Process {
        id: clipboard
        readonly property string script: Listing.pathOf(Qt.resolvedUrl("clipboard.sh").toString())
        property int left: 0
        property int code: 0
        command: ["bash", script, "paste"]

        function part() {
            if (--left > 0)
                return;
            const text = offered.text, cut = text.startsWith("move\n");
            const uris = Listing.filesIn(text.slice(text.indexOf("\n") + 1));
            if (code !== 0)
                changes.told(qsTr("The clipboard could not be read. Copy the files again."));
            else if (uris.length === 0)
                changes.told(qsTr("There are no files on the clipboard."));
            else
                changes.carry(uris, changes.current.work[1], !cut, cut);
            changes.current = null;
            changes.next();
        }

        stdout: StdioCollector { id: offered; onStreamFinished: clipboard.part() }
        onExited: code => {
            clipboard.code = code;
            part();
        }
    }

    function start(work: var, doing: string, cut = false, drive = null) {
        acted();
        waiting = waiting.concat({ work: work, doing: doing, cut: cut, drive: drive });
        next();
    }

    function next() {
        if (current !== null || waiting.length === 0)
            return;
        current = waiting[0];
        waiting = waiting.slice(1);
        if (current.work[0] === "paste") {
            clipboard.left = 2;
            clipboard.running = true;
            return;
        }
        job.left = 3;
        job.exec(["bash", Listing.pathOf(Qt.resolvedUrl("change.sh").toString()),
            ...(current.drive ? ["on", current.drive.uuid] : []), ...current.work]);
    }

    Process {
        id: job
        property int left: 0
        property int code: 0
        readonly property var said: errors.text.trim().split("\n")
        /*! How much is copied, or 0 while that is not known. */
        readonly property int percent: Number(said.filter(line => /^% \d+$/.test(line)).pop()?.slice(2) ?? 0)

        // Its words can come after its end.
        function part() {
            if (--left > 0)
                return;
            const uris = names.text.trim().split("\n").filter(uri => uri !== "");
            const stopped = changes.current.stopped;
            const reason = said.filter(line => !/^[%=] /.test(line)).pop() ?? "";
            const undid = changes.current.work[0] === "undo" ? said.find(line => line.startsWith("= "))?.slice(2) : undefined;
            if (changes.current.cut && uris.length > 0)
                Quickshell.execDetached(["bash", clipboard.script, "used"]);
            const drive = changes.current.drive;
            changes.current = null;
            if (drive)
                drive.over(uris.length > 0);
            else if (uris.length > 0)
                changes.made(uris);
            changes.done();
            if (undid)
                changes.undone(changes.undoneText(undid));
            if (stopped && code !== 0)
                changes.noted(qsTr("Copying was stopped."));
            else if (code !== 0)
                changes.told(qsTr("Not done: %1.").arg(Listing.shown(reason) || qsTr("it was broken off")));
            changes.next();
        }

        stdout: StdioCollector { id: names; onStreamFinished: job.part() }
        // Read as it comes. It keeps what the last one said until this one says something, which
        // is why the script does so at once.
        stderr: StdioCollector { id: errors; waitForEnd: false; onStreamFinished: job.part() }
        onExited: code => {
            job.code = code;
            part();
        }
    }

    Question {
        id: naming
        parentWindow: changes.parentWindow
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
        parentWindow: changes.parentWindow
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
        parentWindow: changes.parentWindow
        title: qsTr("Empty Trash")
        text: qsTr("Empty the trash now? What is in it is gone for good.")
        answer: qsTr("Empty")
        onAnswered: changes.start(["empty"], qsTr("Emptying the trash..."))
    }
}
