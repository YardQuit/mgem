// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtCore
import QtQuick
import Quickshell.Io
import Mgem.Toolkit
import "Listing.js" as Listing

/*!
    A window on a folder. A folder in it opens in the same window; the close box
    goes back up, and closes the window at the top. It changes nothing on disk.
*/
FrameWindow {
    id: win

    /*! The folder that is shown, as a URI. */
    required property string folder

    /*! The close box was clicked at the top. */
    signal finished

    readonly property string home: placeOf(StandardPaths.HomeLocation)
    readonly property bool atTop: folder === home || Listing.parentOf(folder) === ""
    property string order: "name"
    /*! What to select once the folder is read. */
    property string wanted: ""
    /*! A message in the info line, until something else is done. */
    property string notice: ""

    function placeOf(location: int): string {
        return Listing.uriOf(decodeURIComponent(StandardPaths.writableLocation(location).toString()).replace(/^file:\/\//, ""));
    }

    function show(uri: string, selected: string) {
        notice = "";
        wanted = selected;
        folder = uri;
    }

    function up() {
        if (Listing.parentOf(folder) !== "")
            show(Listing.parentOf(folder), folder);
    }

    function open(item: var) {
        notice = "";
        if (item.folder)
            show(item.uri, "");
        else if (item.type === "inode/symlink")
            notice = "What this link points to is gone.";
        else if (!item.readable)
            notice = "You have no permission to read this file.";
        else if (Listing.isProgram(item.type, item.executable))
            refuse();
        else
            checker.createObject(win, { uri: item.uri });
    }

    function refuse() {
        notice = "This file may be a program. Programs are not started from here.";
    }

    function arrange() {
        const keep = wanted || (grid.selected?.uri ?? "");
        wanted = "";
        grid.items = Listing.sorted(reader.items, order);
        grid.select(keep);
    }

    title: Listing.titleOf(folder, home)
    info: notice || (reader.loading ? "Reading..." : reader.error ? "Cannot be read: " + reader.error + "."
        : Listing.summary(reader.items))
    implicitWidth: 700
    implicitHeight: 480
    flickable: grid
    onCloseRequested: atTop ? finished() : up()
    // Closed from outside, such as by a key of the desktop.
    onClosed: finished()
    onOrderChanged: arrange()
    Component.onCompleted: grid.forceActiveFocus()

    FolderReader {
        id: reader
        folder: win.folder
        places: ({
            [win.home]: "user-home",
            [win.placeOf(StandardPaths.DocumentsLocation)]: "folder-documents",
            [win.placeOf(StandardPaths.DownloadLocation)]: "folder-download",
            [win.placeOf(StandardPaths.MusicLocation)]: "folder-music",
            [win.placeOf(StandardPaths.PicturesLocation)]: "folder-pictures",
            [win.placeOf(StandardPaths.MoviesLocation)]: "folder-videos"
        })
        onLoaded: win.arrange()
    }

    // The name may say one thing and the contents another. The system opens a file
    // by its contents, so those are looked at first.
    Component {
        id: checker

        Process {
            id: check
            required property string uri
            property int left: 2

            function part() {
                if (--left > 0)
                    return;
                if (Listing.mayOpen(answer.text))
                    opener.createObject(win, { uri: uri });
                else
                    win.refuse();
                destroy();
            }

            command: Listing.checkCommand(uri)
            running: true
            stdout: StdioCollector { id: answer; onStreamFinished: check.part() }
            onExited: part()
        }
    }

    Component {
        id: opener

        Process {
            id: opening
            required property string uri
            command: Listing.openCommand(uri)
            running: true
            onExited: code => {
                if (code !== 0)
                    win.notice = "Cannot be opened. No program for this kind of file may be installed.";
                opening.destroy();
            }
        }
    }

    FileGrid {
        id: grid
        anchors.fill: parent
        pixels: win.pixels
        onOpened: item => win.open(item)
        onSelectedChanged: win.notice = ""
        onMenuRequested: (x, y) => menu.openAt(grid, x, y)

        Shortcut { sequences: ["Backspace", "Alt+Up"]; onActivated: win.up() }
        Shortcut { sequences: [StandardKey.Refresh]; onActivated: reader.refresh() }
        Shortcut { sequence: "Ctrl+H"; onActivated: reader.hidden = !reader.hidden }
        Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }
    }

    MenuPopup {
        id: menu

        MenuItem { text: "Open"; keys: "Enter"; enabled: grid.selected !== null; onTriggered: win.open(grid.selected) }
        MenuItem { text: "Go up"; keys: "Backspace"; enabled: Listing.parentOf(win.folder) !== ""; onTriggered: win.up() }
        MenuItem { line: true }
        MenuItem { text: "Sort by name"; checked: win.order === "name"; onTriggered: win.order = "name" }
        MenuItem { text: "Sort by date"; checked: win.order === "date"; onTriggered: win.order = "date" }
        MenuItem { text: "Sort by size"; checked: win.order === "size"; onTriggered: win.order = "size" }
        MenuItem { line: true }
        MenuItem {
            text: "Hidden files"
            keys: "^H"
            checked: reader.hidden
            onTriggered: reader.hidden = !reader.hidden
        }
        MenuItem { text: "Refresh"; keys: "F5"; onTriggered: reader.refresh() }
    }
}
