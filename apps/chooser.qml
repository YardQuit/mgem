//@ pragma AppId mgem-chooser
// SPDX-License-Identifier: GPL-3.0-or-later
// Has the person choose files or a folder for another program. mgem-files-portal starts it, with what is asked as JSON
// in file descriptor 4, and waits for what is said back in file descriptor 3: a number on a line every second, as a
// sign that this does not hang, and at the end a line of JSON, whose "end" is "chosen", "left" or "locked".
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Choosing
import Mgem.Files
import Mgem.Hyprland
import Mgem.Settings

ShellRoot {
    id: root

    readonly property var asked: JSON.parse(question.text())
    property bool done: false

    function end(how: string) {
        // The window goes when something was chosen, too.
        if (done)
            return;
        done = true;
        const kind = picker.types[picker.type];
        back.setText(JSON.stringify({
            end: how, uris: how === "chosen" ? picker.uris : [], reals: how === "chosen" ? picker.reals : [],
            type: kind && !kind.own ? picker.type : -1, chosen: picker.options, folder: Listing.pathOf(picker.folder),
            size: [Math.round(picker.width), Math.round(picker.height)]
        }) + "\n");
        Qt.quit();
    }

    // Dresses the window as the settings say.
    Settings { id: settings }

    FileView { id: question; path: "/proc/self/fd/4"; blockLoading: true }

    FileView {
        id: back
        path: "/proc/self/fd/3"
        blockWrites: true
        atomicWrites: false
        preload: false
        onSaveFailed: Qt.exit(1)
    }
    Timer {
        // FileView writes nothing when the text is that of the last time.
        property int count: 0
        interval: 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: if (!root.done) back.setText(++count + "\n")
    }

    // The window goes with the lock, which never comes while the window has the keyboard. A question for a password
    // lies over it and does no harm.
    ScreenFacts {
        id: facts
        watching: !picker.active
        onTold: root.show()
        onClosed: why => {
            if (why === "locked")
                root.end("locked");
            else
                root.show();
        }
        Component.onCompleted: ask()
    }

    property bool shown: false
    function show() {
        if (shown || done)
            return;
        shown = true;
        const folder = asked.folder === "" ? "" : Listing.resolved("file:///", asked.folder, "");
        if (asked.way === "save")
            picker.save(folder, asked.name);
        else if (asked.way === "open")
            picker.open(folder);
        else
            picker.openFolder(folder);
    }

    FilePicker {
        id: picker
        // The portal hands on which window of the program it is, but only for a program that speaks Wayland itself.
        parentWindow: null
        calling: root.asked.title
        asker: root.asked.asker
        keyboardFollows: !settings.values.clickFocus
        several: root.asked.several
        names: root.asked.names
        // Files of other types can be opened too, when the person knows better. What is saved has to be of one that the
        // program knows.
        types: {
            const types = root.asked.types;
            return root.asked.way !== "open" || types.length === 0 || types.some(FileTypes.isAll) ? types
                : [...types, { name: qsTr("All files"), patterns: ["*"], kinds: [], own: true }];
        }
        type: root.asked.type
        choices: root.asked.choices
        options: root.asked.choices.map(choice => choice.chosen)
        implicitWidth: root.asked.size[0] ?? usualSize.width
        implicitHeight: Math.min(room.height, root.asked.size[1] ?? usualSize.height)
        onChosen: root.end("chosen")
        onVisibleChanged: if (!visible && root.shown) Qt.callLater(root.end, "left")
    }
}
