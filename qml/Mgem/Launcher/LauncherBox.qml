// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit
import "ProgramRules.js" as ProgramRules

/*! The inside of Launcher: what is typed, and the programs that fit it with the best one lit. */
Rectangle {
    id: box

    /*! The programs, as ProgramList has them. */
    property var programs: []
    property PixelGrid pixels: PixelGrid {}
    /*! What is typed. */
    property alias text: entry.text

    /*! The program with this id is to be started. */
    signal started(id: string)

    readonly property real edge: 12

    // It keeps its height, so that nothing jumps while someone types.
    implicitHeight: list.y + list.height + pixels.line
    radius: Theme.corner
    color: Theme.paper
    border.width: pixels.line
    border.color: Theme.ink
    Component.onCompleted: entry.takeFocus()

    // A click beside the lines is not one outside.
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

    TextBox {
        id: entry
        objectName: "entry"
        x: box.edge
        y: box.edge
        width: parent.width - 2 * box.edge
        label: qsTr("Program")
        pixels: box.pixels
        onAccepted: list.choose()
        Keys.onPressed: event => {
            const by = { [Qt.Key_Down]: 1, [Qt.Key_Up]: -1, [Qt.Key_PageDown]: 8, [Qt.Key_PageUp]: -8 }[event.key];
            event.accepted = by !== undefined;
            if (event.accepted && list.count > 0)
                list.currentIndex = Math.max(0, Math.min(list.count - 1, list.currentIndex + by));
        }
    }

    PickList {
        id: list
        objectName: "list"
        x: box.pixels.line
        y: box.pixels.snap(entry.y + entry.height + box.edge)
        width: parent.width - 2 * x
        height: 8 * box.pixels.snap(Theme.fontSize + 16) + box.edge
        clip: true
        first: true
        items: ProgramRules.ranked(box.programs, box.text)
        pixels: box.pixels
        onChosen: id => box.started(id)

        Label {
            x: 18
            y: 8
            visible: list.count === 0
            text: qsTr("Nothing found.")
        }
    }
}
