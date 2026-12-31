// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Menus
import Mgem.Toolkit
import "Listing.js" as Listing

/*!
    A window on a folder. A folder in it opens in the same window; the close box
    goes back up, and closes the window at the top or with Shift. Files are changed through Changes.
    Typing narrows the folder down to the names that have the text, as FileSearch does.
*/
FrameWindow {
    id: win

    /*! The folder that is shown, as a URI. */
    required property string folder

    /*! The close box was clicked at the top. */
    signal finished
    /*! A picture, by its path, is to be the wallpaper. */
    signal wallpaperChosen(path: string)
    /*! A picture, by its path, is to be changed. */
    signal pictureEdited(path: string)
    /*! The drive that \a folder is on, a URI, is to be let go. */
    signal ejectRequested(folder: string)
    /*!
        A program is to be found for the files \a uris, as OpenWith does. The usual way to open the file has
        \a failed, or the person wants to choose one.
    */
    signal programWanted(uris: var, failed: bool)
    /*! The person wants the files sorted by something else. */
    signal orderRequested(order: string)

    readonly property string home: places.home
    readonly property bool atTop: folder === home || folder.replace(/\/$/, "") === Listing.driveOf(folder) || Listing.parentOf(folder) === ""
    /*! What the files are sorted by: "name", "date", "size" or "type". */
    property string order: "name"
    /*! How files are shown, as in FileGrid. */
    property alias fileView: grid.fileView
    /*! Whether one click opens, as in FileGrid. */
    property alias oneClick: grid.oneClick
    /*! What to select once the folder is read, by URIs. */
    property var wanted: []
    /*! A message in the info line, until something else is done. */
    property string notice: ""
    /*! What the window adds to the menu bar. */
    readonly property var menus: [viewMenu]

    function show(uri: string, selected: string) {
        notice = "";
        wanted = selected !== "" ? [selected] : [];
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
        const next = wanted;
        wanted = [];
        fill(Listing.sorted(reader.items, order), next);
    }

    // A message stays when it is not the person who changes what is selected.
    property bool filling: false
    function fill(items: var, wanted: var) {
        filling = true;
        search.show(items, wanted);
        filling = false;
    }

    /*! Whether files are being changed. The program must not end before that is done. */
    readonly property bool busy: changes.busy
    readonly property var chosen: grid.chosen.map(item => item.uri)
    // The path of the picture that is selected, or empty when it is none that can be read.
    readonly property string picturePath: grid.selected && Listing.isPicture(grid.selected.type) && grid.selected.readable
        ? Listing.pathOf(grid.selected.uri) : ""
    readonly property bool inTrash: folder.startsWith("trash:")
    readonly property bool ours: folder.startsWith("file:///")

    title: Listing.titleOf(folder, home)
    info: notice || changes.doing || (reader.loading ? "Reading..." : reader.error ? "Cannot be read: " + reader.error + "."
        : Listing.summary(reader.items, grid.chosen))
    implicitWidth: 700
    implicitHeight: 480
    flickable: grid
    onCloseRequested: entirely => entirely || atTop ? finished() : up()
    // Closed from outside, such as by a key of the desktop.
    onClosed: finished()
    onOrderChanged: arrange()
    onFolderChanged: search.close()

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
        onFailed: uri => win.programWanted([uri], true)
    }

    Changes {
        id: changes
        parentWindow: win
        onActed: search.forget()
        // What was said before is over when something else is done.
        onBusyChanged: if (busy) win.notice = ""
        onTold: reason => win.notice = reason
        onNoted: text => win.notice = text
        onUndone: text => win.notice = text
        onMade: uris => {
            const here = uris.filter(uri => Listing.parentOf(uri) === win.folder.replace(/(.)\/$/, "$1"));
            if (here.length === 0)
                return;
            if (here.every(uri => reader.items.some(item => item.uri === uri)))
                win.fill(search.items, here);
            else
                win.wanted = here;
        }
        onDone: reader.refresh()
    }

    FileSearch {
        id: search
        width: parent.width
        height: implicitHeight
        grid: grid
        pixels: win.pixels
        onBackRequested: win.up()
    }

    FileColumns {
        id: columns
        anchors.top: search.bottom
        width: parent.width
        height: implicitHeight
        grid: grid
        order: win.order
        onOrderRequested: order => win.orderRequested(order)
    }

    FileGrid {
        id: grid
        anchors { top: columns.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
        pixels: win.pixels
        onOpened: item => win.open(item)
        ready: !reader.loading
        onMarksChanged: if (!win.filling) win.notice = ""
        onMenuRequested: (x, y) => menu.openAt(grid, x, y)
        onRenameRequested: item => { if (win.ours) changes.rename(item); }
        onTrashRequested: items => { if (win.ours && win.chosen.length > 0) changes.trash(win.chosen); }
        onCopyRequested: (items, cut) => { if (win.ours && win.chosen.length > 0) changes.copy(win.chosen, cut); }
        onPasteRequested: { if (win.ours) changes.paste(win.folder); }
        onUndoRequested: changes.undo()
        onDropped: (uris, item, copy) => changes.bring(uris, item?.uri ?? win.folder, copy)

        Shortcut { sequences: ["Alt+Up"]; onActivated: win.up() }
        Shortcut { sequences: [StandardKey.Refresh]; onActivated: reader.refresh() }
        Shortcut { sequence: "Ctrl+H"; onActivated: reader.hidden = !reader.hidden }
        Shortcut { sequence: "Ctrl+Shift+N"; enabled: win.ours; onActivated: changes.newFolder(win.folder) }
        Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }
    }

    AppMenu {
        id: viewMenu
        title: qsTr("View")
        role: "view"

        MenuItem { text: qsTr("Find..."); keys: "^F"; onTriggered: search.find() }
    }

    MenuPopup {
        id: menu

        MenuItem { text: "Open"; keys: "Enter"; enabled: grid.selected !== null; onTriggered: win.open(grid.selected) }
        MenuItem { text: "Open with..."; enabled: Listing.oneKind(grid.chosen); onTriggered: win.programWanted(win.chosen, false) }
        MenuItem {
            text: "Edit picture"
            enabled: win.picturePath !== "" && Listing.isEditable(grid.selected.type)
            onTriggered: win.pictureEdited(win.picturePath)
        }
        MenuItem {
            text: "Use as wallpaper"
            enabled: win.picturePath !== ""
            onTriggered: win.wallpaperChosen(win.picturePath)
        }
        MenuItem { text: "Stop copying"; present: changes.copying; onTriggered: changes.stop() }
        MenuItem {
            text: "Eject"
            present: Listing.driveOf(win.folder) !== ""
            onTriggered: win.ejectRequested(win.folder)
        }
        MenuItem { text: "Go up"; keys: "Backspace"; enabled: Listing.parentOf(win.folder) !== ""; onTriggered: win.up() }
        MenuItem { line: true }
        MenuItem { text: "Undo"; keys: "^Z"; onTriggered: changes.undo() }
        MenuItem { text: "New folder..."; present: win.ours; onTriggered: changes.newFolder(win.folder) }
        MenuItem { text: "Rename..."; keys: "F2"; present: win.ours; enabled: grid.selected !== null; onTriggered: changes.rename(grid.selected) }
        MenuItem { text: "Duplicate"; present: win.ours; enabled: win.chosen.length > 0; onTriggered: changes.bring(win.chosen, win.folder, true) }
        MenuItem { text: "Cut"; keys: "^X"; present: win.ours; enabled: win.chosen.length > 0; onTriggered: changes.copy(win.chosen, true) }
        MenuItem { text: "Copy"; keys: "^C"; present: win.ours; enabled: win.chosen.length > 0; onTriggered: changes.copy(win.chosen, false) }
        MenuItem { text: "Paste"; keys: "^V"; present: win.ours; onTriggered: changes.paste(win.folder) }
        MenuItem { text: "Move to Trash"; keys: "Del"; present: win.ours; enabled: win.chosen.length > 0; onTriggered: changes.trash(win.chosen) }
        MenuItem {
            text: "Put back"
            present: win.inTrash
            // What is inside a folder there has no place of its own to go back to.
            enabled: win.chosen.length > 0 && win.chosen.every(uri => Listing.parentOf(uri) === "trash:///")
            onTriggered: changes.restore(win.chosen)
        }
        MenuItem { text: "Empty Trash..."; present: win.inTrash; enabled: reader.items.length > 0; onTriggered: changes.emptyTrash() }
        MenuItem { text: "Select all"; keys: "^A"; enabled: reader.items.length > 0; onTriggered: grid.selectAll() }
        MenuItem { line: true }
        MenuItem { text: "Sort by name"; checked: win.order === "name"; onTriggered: win.orderRequested("name") }
        MenuItem { text: "Sort by date"; checked: win.order === "date"; onTriggered: win.orderRequested("date") }
        MenuItem { text: "Sort by size"; checked: win.order === "size"; onTriggered: win.orderRequested("size") }
        MenuItem { text: "Sort by type"; checked: win.order === "type"; onTriggered: win.orderRequested("type") }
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
