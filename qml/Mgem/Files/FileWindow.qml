// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "Listing.js" as Listing

/*!
    A window on a folder. A folder in it opens in the same window; the close box
    goes back up, and closes the window at the top. Files are changed through Changes.
*/
FrameWindow {
    id: win

    /*! The folder that is shown, as a URI. */
    required property string folder

    /*! The close box was clicked at the top. */
    signal finished
    /*! A picture, by its path, is to be the wallpaper. */
    signal wallpaperChosen(path: string)

    readonly property string home: places.home
    readonly property bool atTop: folder === home || folder.replace(/\/$/, "") === Listing.driveOf(folder) || Listing.parentOf(folder) === ""
    property string order: "name"
    /*! What to select once the folder is read. */
    property string wanted: ""
    /*! A message in the info line, until something else is done. */
    property string notice: ""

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
        opener.open(item);
    }

    function arrange() {
        const keep = wanted || (grid.selected?.uri ?? "");
        wanted = "";
        grid.items = Listing.sorted(reader.items, order);
        grid.select(keep);
    }

    /*! Whether files are being changed. The program must not end before that is done. */
    readonly property bool busy: changes.busy
    readonly property bool inTrash: folder.startsWith("trash:")
    readonly property bool ours: folder.startsWith("file:///")

    title: Listing.titleOf(folder, home)
    info: notice || changes.doing || (reader.loading ? "Reading..." : reader.error ? "Cannot be read: " + reader.error + "."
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
        places: places.icons
        onLoaded: win.arrange()
    }

    Places { id: places }

    Opener {
        id: opener
        onFolderOpened: uri => win.show(uri, "")
        onRefused: reason => win.notice = reason
    }

    Changes {
        id: changes
        onTold: reason => win.notice = reason
        onMade: uri => {
            if (Listing.parentOf(uri) !== win.folder.replace(/(.)\/$/, "$1"))
                return;
            if (reader.items.some(item => item.uri === uri))
                grid.select(uri);
            else
                win.wanted = uri;
        }
        onDone: reader.refresh()
    }

    FileGrid {
        id: grid
        anchors.fill: parent
        pixels: win.pixels
        onOpened: item => win.open(item)
        onSelectedChanged: win.notice = ""
        onMenuRequested: (x, y) => menu.openAt(grid, x, y)
        onRenameRequested: item => { if (win.ours) changes.rename(item); }
        onTrashRequested: item => { if (win.ours) changes.trash([item.uri]); }
        onDropped: (uris, item, copy) => changes.bring(uris, item?.uri ?? win.folder, copy)

        Shortcut { sequences: ["Backspace", "Alt+Up"]; onActivated: win.up() }
        Shortcut { sequences: [StandardKey.Refresh]; onActivated: reader.refresh() }
        Shortcut { sequence: "Ctrl+H"; onActivated: reader.hidden = !reader.hidden }
        Shortcut { sequence: "Ctrl+Shift+N"; enabled: win.ours; onActivated: changes.newFolder(win.folder) }
        Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }
    }

    MenuPopup {
        id: menu

        MenuItem { text: "Open"; keys: "Enter"; enabled: grid.selected !== null; onTriggered: win.open(grid.selected) }
        MenuItem {
            readonly property string path: grid.selected ? Listing.pathOf(grid.selected.uri) : ""
            text: "Use as wallpaper"
            enabled: path !== "" && Listing.isPicture(grid.selected.type) && grid.selected.readable
            onTriggered: win.wallpaperChosen(path)
        }
        MenuItem { text: "Go up"; keys: "Backspace"; enabled: Listing.parentOf(win.folder) !== ""; onTriggered: win.up() }
        MenuItem { line: true }
        MenuItem { text: "New folder..."; present: win.ours; onTriggered: changes.newFolder(win.folder) }
        MenuItem { text: "Rename..."; keys: "F2"; present: win.ours; enabled: grid.selected !== null; onTriggered: changes.rename(grid.selected) }
        MenuItem { text: "Duplicate"; present: win.ours; enabled: grid.selected !== null; onTriggered: changes.bring([grid.selected.uri], win.folder, true) }
        MenuItem { text: "Move to Trash"; keys: "Del"; present: win.ours; enabled: grid.selected !== null; onTriggered: changes.trash([grid.selected.uri]) }
        MenuItem {
            text: "Put back"
            present: win.inTrash
            // What is inside a folder there has no place of its own to go back to.
            enabled: grid.selected !== null && Listing.parentOf(grid.selected.uri) === "trash:///"
            onTriggered: changes.restore(grid.selected.uri)
        }
        MenuItem { text: "Empty Trash..."; present: win.inTrash; enabled: reader.items.length > 0; onTriggered: changes.emptyTrash() }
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
