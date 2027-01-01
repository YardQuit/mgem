// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Settings
import Mgem.Toolkit
import "NoticeRules.js" as Rules

/*!
    A window with the notices of programs that are kept. It reads the file of mgem-keep-notices and has mgem-shell
    change it.
*/
SmallWindow {
    id: win

    required property Settings settings

    /*! The window is done with. */
    signal finished

    /*! Shows the one with this \a id, or only the list. */
    function show(id: real) {
        read();
        if (id > 0)
            inside.choose(id);
        inside.Window.window?.requestActivate();
    }

    function read() {
        inside.notices = Rules.kept(file.text());
    }

    // Asks mgem-shell for something.
    function call(words: var): var {
        return ["quickshell", "ipc", "--path", "/usr/share/mgem/apps/shell.qml", "call", "notices"].concat(words);
    }

    title: qsTr("Notices")
    implicitWidth: Math.min(Theme.fontSize * 57, room.width)
    implicitHeight: Math.min(Theme.fontSize * 40, room.height)
    least: Qt.size(Math.min(Theme.fontSize * 46, room.width), Math.min(Theme.fontSize * 26, room.height))
    paged: inside
    onCloseRequested: finished()
    onClosed: finished()

    Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }
    Shortcut { sequences: [StandardKey.Cancel]; onActivated: if (!inside.goBack()) win.finished() }
    Shortcut { sequences: [StandardKey.Find]; onActivated: inside.find() }

    NoticesView {
        id: inside
        anchors.fill: parent
        anchors.bottomMargin: foot.height
        pixels: win.pixels
        values: win.settings.values
        trouble: helper.known && !helper.there
            ? qsTr("Nothing can be changed now: MGEM does not take the notices of programs, or its menu bar does not run.")
            : ""
        onAsked: (what, notice, action) => Quickshell.execDetached(win.call(["ask",
            JSON.stringify(Rules.wishFor(what, notice, action))]))
        onChoiceAsked: (program, show) => {
            win.settings.save(values => ({ notices: Look.withNotices(values, program, show) }));
        }
    }

    CloseFoot {
        id: foot
        closing: () => win.finished()
        pixels: win.pixels
    }

    readonly property AppNames names: AppNames {}

    WatchedFile {
        id: file
        place: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/mgem/notices.json"
        onChanged: win.read()
    }

    // Whether there is someone to ask.
    Process {
        id: helper
        property bool known: false
        property bool there: false
        running: true
        command: win.call(["serving"])
        stdout: StdioCollector { id: said }
        onExited: {
            there = said.text.trim().split("\n").pop() === "yes";
            known = true;
        }
    }
}
