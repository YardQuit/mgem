// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Settings
import Mgem.Toolkit

/*!
    Puts back the usual settings of MGEM's parts, by "mgem reset". It has a size of its own and floats in every mode.
    In a session that has the usual settings after two that failed, it opens by itself and says so.
*/
FrameWindow {
    id: win

    /*! The window is done with. */
    signal finished

    title: qsTr("Control Panel/Usual settings/")
    form: Frame.Accessory
    implicitWidth: Math.min(panel.implicitWidth, room.width)
    // With the title and the edges of the frame.
    implicitHeight: Math.min(panel.implicitHeight + Theme.fontSize + 16, room.height)
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    onCloseRequested: finished()
    paged: panel.view
    onClosed: finished()

    Shortcut { sequences: [StandardKey.Close, StandardKey.Cancel]; onActivated: win.finished() }

    UsualPanel {
        id: panel
        anchors.fill: parent
        failed: folders.usual !== ""
        busy: deed.running
        pixels: win.pixels
        onAsked: parts => deed.exec(["mgem", "reset", "--yes"].concat(parts))
        onUndoAsked: deed.exec(["mgem", "reset", "--undo", "--yes"])
        onFaultAsked: Quickshell.execDetached(["mgem-text", folders.usual + "/fault.txt"])
        onFinished: win.finished()

        Folders { id: folders }
    }

    Process {
        id: listing
        command: ["mgem", "reset", "--list", "--json"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    panel.known = JSON.parse(text);
                } catch (error) {
                    // What is wrong comes on the other channel.
                }
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text !== "") win.tell(text) }
    }

    // Shows why something could not be done.
    function tell(text: string) {
        panel.trouble = true;
        const said = text.trim().replace(/^mgem( reset)?: /, "");
        panel.note = said.charAt(0).toUpperCase() + said.slice(1);
    }

    Process {
        id: deed
        stderr: StdioCollector { id: complaint }
        onExited: code => {
            panel.trouble = false;
            panel.note = "";
            if (code !== 0)
                win.tell(complaint.text || qsTr("It could not be done."));
            panel.chosen = [];
            listing.running = true;
        }
    }
}
