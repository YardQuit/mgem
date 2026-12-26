// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Toolkit
import "Desktop.js" as Desktop
import "Listing.js" as Listing

/*!
    The icons on the desktop: the system, the home folder, the drives, what is in the
    person's Desktop folder, and the trash.
*/
Item {
    id: root

    property PixelGrid pixels: PixelGrid {}
    /*! The drives, as Drives has them. */
    property var drives: []
    /*! What releasing the selected drive is called, or empty when there is nothing to release. */
    property string releaseName: ""
    /*! The selected item, or null. */
    readonly property alias selected: grid.selected

    /*! A folder is to be shown in a window. */
    signal folderOpened(uri: string)
    /*! Something was not opened. \a reason is a sentence. */
    signal refused(reason: string)
    /*! A drive, one of \l drives, was opened. */
    signal driveOpened(drive: var)
    /*! A drive is to be released. */
    signal driveReleased(drive: var)
    /*! What cannot be noticed by itself is to be looked at again. */
    signal refreshed

    readonly property int rows: Math.max(1, Math.floor((height - grid.topMargin) / grid.cellHeight))

    function arrange() {
        const kept = grid.selected?.uri ?? "";
        grid.items = Desktop.arrange(places, drives, Listing.sorted(files.items, "name"), trash.items.length > 0, rows);
        grid.select(kept);
    }

    function open(item: var) {
        if (item.drive)
            driveOpened(item);
        else
            opener.open(item);
    }

    onRowsChanged: arrange()
    onDrivesChanged: arrange()
    Component.onCompleted: arrange()

    Places { id: places }

    FolderReader {
        id: files
        // Some have no such folder and use the home folder, which has its own icon.
        folder: places.desktop === places.home ? "" : places.desktop
        places: places.icons
        onLoaded: root.arrange()
    }

    FolderReader {
        id: trash
        folder: places.trash
        onLoaded: root.arrange()
    }

    Opener {
        id: opener
        onFolderOpened: uri => root.folderOpened(uri)
        onRefused: reason => root.refused(reason)
    }

    FileGrid {
        id: grid
        anchors.fill: parent
        flow: GridView.FlowTopToBottom
        cellWidth: pixels.snap(110 * Theme.smallFontSize / 13)
        pixels: root.pixels
        backed: true
        onOpened: item => root.open(item)
        onMenuRequested: (x, y) => menu.openAt(grid, x, y)
    }

    MenuPopup {
        id: menu

        MenuItem { text: "Open"; keys: "Enter"; enabled: grid.selected !== null; onTriggered: root.open(grid.selected) }
        MenuItem {
            text: root.releaseName || "Release"
            enabled: root.releaseName !== ""
            onTriggered: root.driveReleased(grid.selected)
        }
        MenuItem { line: true }
        MenuItem {
            text: "Refresh"
            onTriggered: {
                files.refresh();
                trash.refresh();
                root.refreshed();
            }
        }
        MenuItem { text: "Control Panel..."; onTriggered: Quickshell.execDetached(["mgem-control"]) }
    }
}
