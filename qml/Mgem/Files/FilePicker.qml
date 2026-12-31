// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit
import "Listing.js" as Listing

/*! A window to choose a file in, to open it or to save something as it. */
FrameWindow {
    id: win

    // It can be made larger, and without a window that it belongs to it would be laid out as a program's own.
    required parentWindow

    /*! The folder that is shown, as a URI. */
    property string folder: places.home
    /*! Whether a name can be typed, for a file that need not be there. */
    property bool saving: false

    /*! Whether what is saved takes the place of no file: the name that is proposed is then one that the shown folder
        does not have. A name that was typed or chosen stays. */
    property bool keeps: false
    // The name that was asked for, and the one that was last put in the box for it.
    property string asked
    property string offered

    /*! A file was chosen, by its URI. */
    signal chosen(uri: string)

    /*! Asks for a file to open, first in \a where, a folder, or in the home folder when that is empty. */
    function open(where: string) {
        saving = false;
        start(where);
        grid.forceActiveFocus();
    }

    /*! Asks where to save something. The name is \a name at first. */
    function save(where: string, name: string) {
        saving = true;
        entry.text = asked = offered = name;
        start(where);
        entry.takeFocus();
        entry.select(Listing.stemLength({ name: name, folder: false }));
    }

    function start(where: string) {
        go(where || places.home);
        visible = true;
        // It can be open already, under another window. Before it was ever shown there is none.
        grid.Window.window?.requestActivate();
    }

    function go(uri: string) {
        // A folder that is shown already is not read again.
        if (uri === "" || visible && uri === folder)
            return;
        // Nothing of the folder before may be chosen in this one.
        grid.show([], []);
        folder = uri;
    }

    function pick(item: var) {
        if (item.folder)
            go(item.uri);
        else
            give(item.uri);
    }

    function give(uri: string) {
        visible = false;
        chosen(uri);
    }

    // What the button at the right does.
    function finish() {
        const typed = entry.text.trim().replace(/^~(?=\/)/, Listing.pathOf(places.home));
        if (!saving) {
            if (grid.selected)
                pick(grid.selected);
        } else if (grid.selected && entry.text === grid.selected.name) {
            // The very one that was chosen, however its name is spelled.
            pick(grid.selected);
        } else if (typed.startsWith("/")) {
            give(Listing.uriOf(typed));
        } else if (typed !== "") {
            // Until the folder has been read, what is known is of another one.
            const there = reader.loading ? undefined : reader.items.find(item => item.name === typed);
            if (there?.folder)
                go(there.uri);
            else
                give(there?.uri ?? folder.replace(/\/?$/, "/") + Listing.uriOf("/" + typed).replace("file:///", ""));
        }
    }

    title: saving ? qsTr("Save as") : qsTr("Open")
    form: Frame.Accessory
    resizable: true
    visible: false
    implicitWidth: 560
    implicitHeight: 460
    minimumSize: Qt.size(420, 320)
    onCloseRequested: visible = false
    // Closed from outside, such as by a key of the desktop.
    onClosed: visible = false

    paged: grid

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: win.visible = false }
    Shortcut { sequence: "Alt+Up"; onActivated: win.go(Listing.parentOf(win.folder)) }
    Shortcut { sequence: "Backspace"; enabled: grid.activeFocus; onActivated: win.go(Listing.parentOf(win.folder)) }
    Shortcut { sequence: "Ctrl+H"; onActivated: reader.hidden = !reader.hidden }

    Places { id: places }

    FolderReader {
        id: reader
        // Nothing is read while the window is not shown.
        folder: win.visible ? win.folder : ""
        places: places.icons
        onLoaded: {
            grid.show(Listing.sorted(items, "name"), []);
            if (win.saving && win.keeps && entry.text === win.offered) {
                win.offered = Listing.freeName(items.map(item => item.name), win.asked);
                if (entry.text !== win.offered) {
                    entry.text = win.offered;
                    entry.select(Listing.stemLength({ name: win.offered, folder: false }));
                }
            }
            if (!win.saving && grid.currentIndex < 0 && items.length > 0)
                grid.select(grid.items[0].uri);
        }
    }

    Row {
        id: ways
        x: 14
        y: 12
        spacing: 10
        Button {
            objectName: "up"
            text: qsTr("Up")
            enabled: Listing.parentOf(win.folder) !== ""
            pixels: win.pixels
            onClicked: win.go(Listing.parentOf(win.folder))
        }
        Repeater {
            model: [{ name: qsTr("Home"), uri: places.home }, { name: qsTr("Desktop"), uri: places.desktop },
                { name: qsTr("System"), uri: places.system }]
            Button {
                required property var modelData
                text: modelData.name
                checked: win.folder.replace(/(.)\/$/, "$1") === modelData.uri.replace(/(.)\/$/, "$1")
                pixels: win.pixels
                onClicked: win.go(modelData.uri)
            }
        }
    }

    Label {
        objectName: "where"
        x: ways.x + ways.width + 14
        y: win.pixels.snap(ways.y + (ways.height - height) / 2)
        width: parent.width - x - 14
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideLeft
        text: reader.error ? qsTr("Cannot be read: %1.").arg(reader.error) : Listing.titleOf(win.folder, places.home)
        color: reader.error ? Theme.error : Theme.ink
    }

    Rectangle { y: grid.y - height; width: parent.width; height: win.pixels.line; color: Theme.ink }

    FileGrid {
        id: grid
        objectName: "grid"
        y: win.pixels.snap(ways.y + ways.height + 12)
        width: parent.width
        height: foot.y - y
        clip: true
        fileView: "list"
        pixels: win.pixels
        ready: !reader.loading
        movable: () => false
        takes: () => false
        onOpened: item => win.pick(item)
        // Goes by the address: when the folder is read again, the item is another object, but no other file was chosen.
        readonly property string file: selected && !selected.folder ? selected.uri : ""
        onFileChanged: if (win.saving && file !== "") entry.text = selected.name
    }

    ScrollBar {
        x: parent.width - width - 5
        y: grid.y + 5
        height: grid.height - 10
        overlay: true
        flickable: grid
        pixels: win.pixels
    }

    Item {
        id: foot
        y: win.pixels.snap(parent.height - height)
        width: parent.width
        height: win.pixels.snap(entry.height + 32)

        Rectangle { width: parent.width; height: win.pixels.line; color: Theme.ink }

        TextBox {
            id: entry
            objectName: "entry"
            x: 14
            y: win.pixels.snap(16)
            width: cancel.x - x - 14
            visible: win.saving
            label: qsTr("Name")
            pixels: win.pixels
            onAccepted: win.finish()
        }
        Button {
            id: cancel
            objectName: "cancel"
            x: ok.x - width - 14
            y: ok.y
            text: qsTr("Cancel")
            pixels: win.pixels
            onClicked: win.visible = false
        }
        Button {
            id: ok
            objectName: "ok"
            x: parent.width - width - 26
            y: win.pixels.snap(17)
            width: implicitWidth + 16
            text: win.saving ? qsTr("Save") : qsTr("Open")
            primary: true
            enabled: win.saving ? entry.text.trim() !== "" : grid.selected !== null
            pixels: win.pixels
            onClicked: win.finish()
        }
    }
}
