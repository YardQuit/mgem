// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.Toolkit

/*! A window with a text to edit. It asks before a change is lost. */
FrameWindow {
    id: win

    /*! The file to open, a path or URI, or empty for a new text. */
    property string file
    /*! Whether long lines go on in the next row, as in Editor. */
    property alias wrap: editor.wrap
    /*! Whether the numbers of the lines are shown. */
    property alias numbers: editor.numbers

    /*! The window is done with. */
    signal finished
    /*! Another way to show texts was chosen, as settings by name. */
    signal changed(changes: var)

    /*! A message in the info line, until something else is done. */
    property string notice: ""
    /*! The file could not be read, so there is nothing to edit. */
    property bool failed: false
    // The file is not read yet.
    property bool opening: file !== ""
    /*! The window closes once the text is saved. */
    property bool leaving: false
    property bool finding: false
    property string wish: ""

    readonly property string name: disk.uri === "" ? qsTr("New text") : Listing.shown(Listing.nameOf(disk.uri))

    function save() {
        notice = "";
        if (failed || opening)
            return;
        if (disk.busy)
            next = next ?? save;
        else if (disk.uri === "" || disk.locked !== "")
            askName();
        else if (editor.modified || disk.tag === "new")
            keep(false);
        else if (leaving)
            finished();
    }

    // The person can go on typing; what is typed meanwhile is not saved yet.
    property int asOf: 0
    // What was asked for during a save, to be done after it.
    property var next: null
    // The file that "Changed elsewhere" is about.
    property string about: ""

    function keep(force: bool) {
        if (disk.busy) {
            next = () => keep(force);
            return;
        }
        asOf = editor.changes;
        disk.save(editor.content(), force);
    }
    function keepAs(name: string, force: bool) {
        if (disk.busy) {
            next = () => keepAs(name, force);
            return;
        }
        asOf = editor.changes;
        disk.saveAs(name, editor.content(), force);
    }

    // Does what waited for the save, or else what follows from how it went.
    function after(then: var) {
        const waiting = next;
        next = null;
        (waiting ?? then)();
    }

    // The window is to be seen when there is something to say, also when it was closed during a save.
    function stay() {
        leaving = false;
        visible = true;
    }

    // A question was answered or not. If nothing is being saved, the window is not being left any more.
    function settle() {
        if (!naming.visible && !over.visible && !disk.busy)
            leaving = false;
    }

    function askName() {
        if (failed || opening)
            return;
        let name = disk.uri === "" ? qsTr("text.txt") : Listing.nameOf(disk.uri);
        // Not everything in it can be kept, so it is not to go in its own place by chance.
        if (disk.lossy)
            name = name.replace(/(.)(\.[^.]*)?$/, (_, end, kind) => end + qsTr(" copy") + (kind ?? ""));
        naming.askFor(name, name.replace(/(.)\.[^.]*$/, "$1").length);
    }

    /*! Closes the window, and asks first when something is not saved. */
    function leave() {
        if (opening) {
            finished();
        } else if (disk.busy && !leaving) {
            leaving = true;
        } else if (editor.modified || disk.busy) {
            // Asked a second time while a save goes on, it may be one that never ends.
            visible = true;
            unsaved.visible = true;
        } else {
            finished();
        }
    }

    function find(replacing: bool) {
        bar.replacing = replacing && !editor.readOnly;
        finding = true;
        bar.takeFocus();
    }

    title: name + (editor.modified ? " *" : "")
    info: notice || (disk.busy ? qsTr("Working...") : failed ? "" : [
        qsTr("Line %1 of %2, column %3").arg(editor.line + 1).arg(editor.starts.length).arg(editor.column),
        disk.locked].filter(part => part).join("  "))
    implicitWidth: 760
    implicitHeight: 560
    flickable: editor.view
    onCloseRequested: leave()
    // Closed from outside, such as by a key of the desktop.
    // It is gone then, though its property says otherwise, and comes back when it has to ask.
    onClosed: {
        visible = false;
        Qt.callLater(leave);
    }
    Component.onCompleted: {
        editor.takeFocus();
        if (file !== "")
            disk.open(file);
    }

    TextFile {
        id: disk
        onOpened: text => {
            editor.name = Listing.nameOf(uri);
            editor.load(text);
            win.opening = false;
            win.notice = tag === "new" ? qsTr("A new file.") : "";
        }
        onSaved: {
            editor.keep(win.asOf);
            // Only now, since other colours for code count as a change.
            editor.name = Listing.nameOf(uri);
            win.notice = qsTr("Saved.");
            win.after(() => {
                const leaving = win.leaving;
                unsaved.visible = false;
                win.leaving = false;
                if (leaving)
                    win.leave();
            });
        }
        onFailed: reason => {
            // Nothing was read, so there is nothing that saving could be meant for.
            win.failed = win.opening;
            win.opening = false;
            win.after(() => { win.notice = reason; win.stay(); });
        }
        onChangedOutside: win.after(() => { win.stay(); win.about = uri; outside.visible = true; })
        onTaken: uri => {
            win.next = null;
            win.visible = true;
            win.wish = uri;
            over.visible = true;
        }
    }

    Editor {
        id: editor
        width: parent.width
        height: parent.height - (bar.visible ? bar.height : 0)
        readOnly: disk.locked !== "" || win.opening || win.failed
        coloured: library.loaded
        pixels: win.pixels
        onMenuRequested: (x, y) => menu.openAt(editor, x, y)
        onCursorPositionChanged: if (!disk.busy) win.notice = ""
    }

    // Looked for first, since a missing module is complained about aloud.
    FileView {
        id: library
        path: "/usr/lib64/qt6/qml/org/kde/syntaxhighlighting/qmldir"
        printErrors: false
        blockLoading: true
    }

    FindBar {
        id: bar
        y: parent.height - height
        width: parent.width
        height: implicitHeight
        visible: win.finding
        editor: editor
        pixels: win.pixels
        onTold: text => win.notice = text
    }

    Shortcut { sequences: [StandardKey.Save]; onActivated: win.save() }
    Shortcut { sequences: ["Ctrl+Shift+S"]; enabled: !win.failed; onActivated: win.askName() }
    Shortcut { sequences: [StandardKey.Close]; onActivated: win.leave() }
    Shortcut { sequences: [StandardKey.Find]; onActivated: win.find(false) }
    Shortcut { sequences: ["Ctrl+H", "Ctrl+R"]; onActivated: win.find(true) }
    Shortcut { sequences: ["F3", "Ctrl+G"]; onActivated: win.finding ? bar.find(false) : win.find(false) }
    Shortcut { sequences: ["Shift+F3", "Ctrl+Shift+G"]; onActivated: win.finding ? bar.find(true) : win.find(false) }
    Shortcut { sequence: "Ctrl+L"; onActivated: going.askFor(String(editor.line + 1), 20) }
    Shortcut {
        sequences: [StandardKey.Cancel]
        enabled: win.finding
        onActivated: { win.finding = false; editor.takeFocus(); }
    }

    MenuPopup {
        id: menu

        MenuItem { text: qsTr("Undo"); keys: "^Z"; enabled: editor.canUndo && !editor.readOnly; onTriggered: editor.undo() }
        MenuItem { text: qsTr("Redo"); keys: "^Y"; enabled: editor.canRedo && !editor.readOnly; onTriggered: editor.redo() }
        MenuItem { line: true }
        MenuItem { text: qsTr("Cut"); keys: "^X"; enabled: editor.selecting && !editor.readOnly; onTriggered: editor.cut() }
        MenuItem { text: qsTr("Copy"); keys: "^C"; enabled: editor.selecting; onTriggered: editor.copy() }
        MenuItem { text: qsTr("Paste"); keys: "^V"; enabled: editor.canPaste && !editor.readOnly; onTriggered: editor.paste() }
        MenuItem { text: qsTr("Select all"); keys: "^A"; onTriggered: editor.selectAll() }
        MenuItem { line: true }
        MenuItem { text: qsTr("Find..."); keys: "^F"; onTriggered: win.find(false) }
        MenuItem { text: qsTr("Replace..."); keys: "^R"; enabled: !editor.readOnly; onTriggered: win.find(true) }
        MenuItem { text: qsTr("Go to line..."); keys: "^L"; onTriggered: going.askFor(String(editor.line + 1), 20) }
        MenuItem { line: true }
        MenuItem { text: qsTr("Save"); keys: "^S"; enabled: !win.failed; onTriggered: win.save() }
        MenuItem { text: qsTr("Save as..."); enabled: !win.failed; onTriggered: win.askName() }
        MenuItem { line: true }
        MenuItem { text: qsTr("Wrap long lines"); checked: win.wrap; onTriggered: win.changed({ textWrap: !win.wrap }) }
        MenuItem { text: qsTr("Line numbers"); checked: win.numbers; onTriggered: win.changed({ textNumbers: !win.numbers }) }
    }

    Question {
        id: unsaved
        title: qsTr("Not saved")
        text: qsTr("Save the changes to \"%1\" before it is closed?").arg(win.name)
        answer: qsTr("Save")
        other: qsTr("Don't save")
        onAnswered: { win.leaving = true; win.save(); }
        onOthered: win.finished()
        onVisibleChanged: if (!visible) win.leaving = false
    }

    Question {
        id: naming
        title: qsTr("Save as")
        text: qsTr("The name of the file. It goes to %1 unless the name begins with / or ~/.").arg(Listing.shown(folder))
        typing: true
        answer: qsTr("Save")
        readonly property string folder: Listing.pathOf(Listing.parentOf(disk.uri)) || Quickshell.env("HOME")
        onAnswered: {
            const typed = entry.trim().replace(/^~(?=\/)/, Quickshell.env("HOME"));
            win.keepAs(Listing.uriOf(typed.startsWith("/") ? typed : folder.replace(/\/$/, "") + "/" + typed), false);
        }
        onVisibleChanged: Qt.callLater(win.settle)
    }

    Question {
        id: over
        title: qsTr("Save as")
        text: qsTr("There is a file \"%1\" already. Is it to be replaced?").arg(Listing.shown(Listing.nameOf(win.wish)))
            + (disk.lossy && win.wish === disk.uri ? " " + qsTr("Its line ends or some of its signs will not stay as they are.") : "")
        onVisibleChanged: Qt.callLater(win.settle)
        answer: qsTr("Replace")
        onAnswered: win.keepAs(win.wish, true)
    }

    Question {
        id: outside
        title: qsTr("Changed elsewhere")
        text: qsTr("Another program has changed \"%1\" or taken it away since it was opened. Save yours in its place?").arg(win.name)
        answer: qsTr("Save mine")
        onAnswered: if (win.about === disk.uri) win.keep(true)
    }

    Question {
        id: going
        title: qsTr("Go to line")
        text: qsTr("The number of the line, 1 to %1.").arg(editor.starts.length)
        typing: true
        answer: qsTr("Go")
        onAnswered: if (/^\d+$/.test(entry.trim())) editor.goTo(Number(entry))
    }
}
