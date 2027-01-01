// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import Mgem.Drives
import Mgem.Toolkit
import "Report.js" as Report

/*!
    The drives of the computer and where they are mounted, as Homeport reports them. It
    only shows them; Homeport does not change anything yet.
*/
SmallWindow {
    id: win

    /*! The window is done with. */
    signal finished

    /*! The lines that are shown, as Report.lines returns them. */
    property var lines: []
    /*! Why there is nothing to show, or empty. */
    property string problem: ""

    // What Homeport said last, so that the lines stay as they are when nothing is new.
    property var seen: null

    /*! Reads the drives again. During a reading, which may have missed something, it waits for the next. */
    function refresh() {
        if (homeport.running)
            again.start();
        else
            homeport.running = true;
    }

    title: qsTr("Drives")
    flickable: page
    implicitWidth: Theme.fontSize * 46
    implicitHeight: Theme.fontSize * 34
    onCloseRequested: finished()
    onClosed: finished()

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: win.finished() }
    Shortcut { sequences: [StandardKey.Refresh]; onActivated: win.refresh() }

    Process {
        id: homeport
        command: ["homeport", "list", "--json"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                if (text === win.seen)
                    return;
                win.seen = text;
                const found = Report.lines(text);
                win.problem = found ? "" : qsTr("Homeport's answer cannot be read.");
                win.lines = found ?? [];
            }
        }
        // A program that is not there does not exit, it only stops running.
        onRunningChanged: if (!running && !ended) win.problem = qsTr("Homeport is not installed.")
        onStarted: ended = false
        onExited: ended = true
        property bool ended: false
    }

    DriveWatch { onChanged: win.refresh() }
    Timer { id: again; interval: 100; onTriggered: win.refresh() }

    Flickable {
        id: page
        anchors.fill: parent
        anchors.bottomMargin: foot.height
        contentWidth: width
        contentHeight: column.height + 28
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: column
            x: 18
            y: 14
            width: page.width - 36
            spacing: 6

            Label {
                width: parent.width
                visible: text !== ""
                text: win.problem || (win.lines.length > 0 ? "" : homeport.running ? qsTr("Reading...")
                    : qsTr("No drives were found."))
                color: win.problem ? Theme.error : Theme.ink
                wrapMode: Text.Wrap
            }

            Repeater {
                model: win.lines

                Item {
                    id: row
                    required property int index
                    required property var modelData
                    readonly property bool isDrive: modelData.kind === "drive"
                    readonly property bool isHeading: modelData.kind === "heading"
                    // A new drive stands a little away from the one before.
                    readonly property real gap: (isDrive || isHeading) && index > 0 ? win.pixels.snap(12) : 0

                    width: column.width
                    height: gap + (isHeading ? headline.height
                        : win.pixels.snap(Math.max(isDrive ? 32 : 0, names.height, state.height)))

                    Accessible.role: isHeading ? Accessible.Heading : Accessible.ListItem
                    Accessible.name: [modelData.name, modelData.detail, modelData.state].filter(part => part).join(", ")

                    Icon {
                        visible: row.isDrive
                        y: row.gap
                        name: row.modelData.icon ?? "drive-harddisk"
                        size: 32
                        ratio: win.pixels.ratio
                    }

                    Headline {
                        id: headline
                        y: row.gap
                        width: parent.width
                        visible: row.isHeading
                        text: row.modelData.name
                        pixels: win.pixels
                        // The line says it.
                        Accessible.ignored: true
                    }
                    Column {
                        id: names
                        visible: !row.isHeading
                        x: win.pixels.snap(44)
                        y: row.gap
                        width: parent.width - x - state.width - 12
                        Label {
                            width: parent.width
                            text: row.modelData.name
                            wrapMode: Text.Wrap
                            font.bold: row.isDrive
                        }
                        Label {
                            width: parent.width
                            visible: text !== ""
                            text: row.modelData.detail ?? ""
                            wrapMode: Text.Wrap
                            color: Theme.dim
                        }
                    }

                    Label {
                        id: state
                        x: parent.width - width
                        y: row.gap
                        width: Math.min(implicitWidth, parent.width * 0.45)
                        text: row.modelData.state ?? ""
                        horizontalAlignment: Text.AlignRight
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }

    CloseFoot {
        id: foot
        closing: () => win.finished()
        pixels: win.pixels
    }
}
