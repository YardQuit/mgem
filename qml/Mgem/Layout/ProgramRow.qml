// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*!
    One window of a layout with its program, and buttons to change that, to split the window or join it with another
    above or below it, and to move or delete its place.
*/
Item {
    id: row

    /*! The number of the place, from 0. */
    property int place: 0
    /*! What the window is called: 2, or 2a. */
    property string called
    /*! Whether it can be split, and whether there is one above or below it to join with. */
    property bool splits: true
    property bool joins: false
    /*! How many places the layout has. */
    property int count: 1
    /*! What is known of its program, in the form that LayoutWindow.programs has. */
    property var program: null
    property PixelGrid pixels: PixelGrid {}

    /*! Another program is to be chosen. */
    signal asked
    /*! The window is to become two above each other. */
    signal split
    /*! It is to be one with the window below it, or with that above it. */
    signal joined
    /*! The place is to stand \a by places further to the right. */
    signal moved(by: int)
    /*! The place is to go. */
    signal deleted

    // The name stands above the buttons where there is no room beside them.
    readonly property bool narrow: width - buttons.width < Theme.fontSize * 10
    readonly property real nameHeight: narrow ? pixels.snap(28) : height
    // Beside them there is room for a long name on two lines.
    implicitHeight: pixels.snap(narrow ? 28 + 6 + choose.height : Math.max(choose.height, Theme.fontSize * 2.5))

    Icon {
        id: icon
        visible: row.program !== null && row.program.icon !== ""
        y: row.pixels.snap((row.nameHeight - height) / 2)
        size: 24
        name: row.program?.icon ?? ""
        picture: row.program?.picture ?? ""
        ratio: row.pixels.ratio
    }
    Label {
        objectName: "program"
        x: icon.visible ? row.pixels.snap(icon.width + 8) : 0
        width: (row.narrow ? row.width : buttons.x - 10) - x
        height: row.nameHeight
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
        maximumLineCount: row.narrow ? 1 : 2
        elide: Text.ElideRight
        color: row.program?.missing ? Theme.warning : Theme.ink
        text: `${row.called}: ` + (row.program?.missing ? qsTr("not installed: %1").arg(row.program.name)
            : row.program?.name ?? qsTr("No program"))
    }
    Row {
        id: buttons
        x: row.narrow ? 0 : row.pixels.snap(row.width - width)
        y: row.pixels.snap(row.narrow ? row.height - height : (row.height - height) / 2)
        spacing: 6
        Button {
            id: choose
            objectName: "choose"
            text: qsTr("Program...")
            pixels: row.pixels
            Accessible.name: qsTr("Program for window %1").arg(row.called)
            onClicked: row.asked()
        }
        Button {
            objectName: "split"
            text: qsTr("Split")
            enabled: row.splits
            pixels: row.pixels
            Accessible.name: qsTr("Split window %1 in two above each other").arg(row.called)
            onClicked: row.split()
        }
        Button {
            objectName: "join"
            text: qsTr("Join")
            enabled: row.joins
            pixels: row.pixels
            Accessible.name: qsTr("Join window %1 with the one below or above it").arg(row.called)
            onClicked: row.joined()
        }
        Button {
            objectName: "left"
            text: "<"
            enabled: row.place > 0
            pixels: row.pixels
            Accessible.name: qsTr("Move place %1 to the left").arg(row.place + 1)
            onClicked: row.moved(-1)
        }
        Button {
            objectName: "right"
            text: ">"
            enabled: row.place < row.count - 1
            pixels: row.pixels
            Accessible.name: qsTr("Move place %1 to the right").arg(row.place + 1)
            onClicked: row.moved(1)
        }
        Button {
            objectName: "gone"
            text: qsTr("Delete place")
            enabled: row.count > 1
            pixels: row.pixels
            onClicked: row.deleted()
        }
    }
}
