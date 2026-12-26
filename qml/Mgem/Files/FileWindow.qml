// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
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
        places: places.icons
        onLoaded: win.arrange()
    }

    Places { id: places }

    Opener {
        id: opener
        onFolderOpened: uri => win.show(uri, "")
        onRefused: reason => win.notice = reason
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
        MenuItem {
            readonly property string path: grid.selected ? Listing.pathOf(grid.selected.uri) : ""
            text: "Use as wallpaper"
            enabled: path !== "" && Listing.isPicture(grid.selected.type) && grid.selected.readable
            onTriggered: win.wallpaperChosen(path)
        }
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
