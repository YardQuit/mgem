// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Toolkit
import "Desktop.js" as Desktop
import "Listing.js" as Listing

/*!
    The icons on the desktop: the system, the home folder, the programs, the drives, what is in the
    person's Desktop folder, and the trash.
*/
Item {
    id: root

    property PixelGrid pixels: PixelGrid {}
    /*! The drives, as Drives has them. */
    property var drives: []
    /*! What letting the selected drive go is called, or empty when there is nothing to let go. */
    property string ejectName: ""
    /*! Whether one click opens, as in FileGrid. */
    property alias oneClick: grid.oneClick
    /*! The selected item, or null. */
    readonly property alias selected: grid.selected

    /*! A folder is to be shown in a window. */
    signal folderOpened(uri: string)
    /*! The programs are to be shown in a window. */
    signal programsOpened
    /*! Something was not opened. \a reason is a sentence. */
    signal refused(reason: string)
    /*!
        A program is to be found for the files \a uris, as OpenWith does. The usual way to open the file has
        \a failed, or the person wants to choose one.
    */
    signal programWanted(uris: var, failed: bool)
    /*! A drive, one of \l drives, was opened. */
    signal driveOpened(drive: var)
    /*! Files were dropped on a drive, by \a uris. \l bring takes them there once it is mounted. */
    signal droppedOnDrive(uris: var, drive: var, copy: bool)
    /*! A drive is to be let go, to be taken out. */
    signal driveEjected(drive: var)
    /*! What cannot be noticed by itself is to be looked at again. */
    signal refreshed

    /*! What is being done with files and takes more than a moment, or what was just undone, or empty. */
    readonly property string doing: note ? note : lasting ? changes.doing : ""
    /*! Whether files are being copied, which \l stopCopying ends. */
    readonly property alias copying: changes.copying
    /*! Whether files are being changed in any way. */
    readonly property alias busy: changes.busy

    /*! Stops copying, and takes away what was copied in part. */
    function stopCopying() {
        changes.stop();
    }

    /*!
        Brings files to \a folder, where \a item, a drive, is mounted. They are copied, or moved
        when they are on that drive already and \a copy is not set. \a over is called when
        nothing more is done with the drive.
    */
    function bring(uris: var, folder: string, item: var, copy: bool, over: var) {
        changes.bring(uris, folder, copy, {
            uuid: item.drive.uuid,
            over: arrived => {
                over();
                // No window shows it.
                if (arrived)
                    say(qsTr("Now on \"%1\".").arg(item.name));
            }
        });
    }

    readonly property int rows: grid.perLine
    readonly property bool working: changes.doing !== ""
    property bool lasting: false
    // It may have been in a folder that is not seen.
    property string note
    Timer { id: noteShown; interval: 4000; onTriggered: root.note = "" }
    function say(text: string) {
        note = text;
        noteShown.restart();
    }
    onWorkingChanged: lasting = false
    Timer { running: root.working; interval: 1000; onTriggered: root.lasting = true }

    /*! Files that were just made and are to be selected, by URIs. */
    property var made: []
    /*! The selected files, by URIs, or none when something else is selected with them. */
    readonly property var chosen: grid.chosen.every(isFile) ? grid.chosen.map(item => item.uri) : []

    function isFile(item: var): bool {
        return files.items.some(file => file.uri === item?.uri);
    }

    function arrange() {
        const wanted = made.filter(uri => isFile({ uri: uri }));
        if (wanted.length > 0)
            made = [];
        grid.show(Desktop.arrange(places, drives, Listing.sorted(files.items, "name"), trash.items.length > 0, rows), wanted);
    }

    function open(item: var) {
        if (item.drive)
            driveOpened(item);
        else if (item.uri === Desktop.programs)
            programsOpened();
        else
            opener.open(item);
    }

    onRowsChanged: arrange()
    onDrivesChanged: arrange()
    Component.onCompleted: {
        arrange();
        changes.tidy();
    }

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
        onFailed: uri => root.programWanted([uri], true)
    }

    Changes {
        id: changes
        onTold: reason => root.refused(reason)
        onUndone: text => root.say(text)
        onMade: uris => {
            files.refresh();
            root.made = uris;
        }
        onDone: {
            files.refresh();
            trash.refresh();
        }
    }

    FileGrid {
        id: grid
        // System, Home, Programs, the drives and Trash stay where they are.
        movable: item => root.isFile(item)
        onRenameRequested: item => { if (root.isFile(item)) changes.rename(item); }
        onTrashRequested: items => { if (root.chosen.length > 0) changes.trash(root.chosen); }
        onCopyRequested: (items, cut) => { if (root.chosen.length > 0) changes.copy(root.chosen, cut); }
        onPasteRequested: changes.paste(places.desktop)
        onUndoRequested: changes.undo()
        onDropped: (uris, item, copy) => {
            // A drive is not mounted for what is no file.
            if (item?.drive && uris.length > 0)
                root.droppedOnDrive(uris, item, copy);
            else
                changes.bring(uris, item?.uri ?? places.desktop, copy);
        }
        anchors.fill: parent
        flow: GridView.FlowTopToBottom
        cellWidth: pixels.snap(placeWidth)
        pixels: root.pixels
        backed: true
        onOpened: item => root.open(item)
        onMenuRequested: (x, y) => menu.openAt(grid, x, y)
    }

    MenuPopup {
        id: menu

        MenuItem { text: "Open"; keys: "Enter"; enabled: grid.selected !== null; onTriggered: root.open(grid.selected) }
        MenuItem { text: "Open with..."; enabled: Listing.oneKind(grid.chosen); onTriggered: root.programWanted(root.chosen, false) }
        MenuItem {
            text: root.ejectName || "Eject"
            enabled: root.ejectName !== ""
            onTriggered: root.driveEjected(grid.selected)
        }
        MenuItem { line: true }
        MenuItem { text: "Stop copying"; present: changes.copying; onTriggered: changes.stop() }
        MenuItem { text: "Undo"; keys: "^Z"; onTriggered: changes.undo() }
        MenuItem { text: "New folder..."; onTriggered: changes.newFolder(places.desktop) }
        MenuItem { text: "Rename..."; keys: "F2"; enabled: root.isFile(grid.selected); onTriggered: changes.rename(grid.selected) }
        MenuItem { text: "Cut"; keys: "^X"; enabled: root.chosen.length > 0; onTriggered: changes.copy(root.chosen, true) }
        MenuItem { text: "Copy"; keys: "^C"; enabled: root.chosen.length > 0; onTriggered: changes.copy(root.chosen, false) }
        MenuItem { text: "Paste"; keys: "^V"; onTriggered: changes.paste(places.desktop) }
        MenuItem { text: "Move to Trash"; keys: "Del"; enabled: root.chosen.length > 0; onTriggered: changes.trash(root.chosen) }
        MenuItem { text: "Empty Trash..."; enabled: trash.items.length > 0; onTriggered: changes.emptyTrash() }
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
