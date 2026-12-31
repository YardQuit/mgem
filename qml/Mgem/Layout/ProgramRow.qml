// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! One place of a layout with its program, and buttons to change that, to move the place and to delete it. */
Item {
    id: row

    /*! The number of the place, from 0. */
    property int place: 0
    /*! How many places the layout has. */
    property int count: 1
    /*! What is known of its program, in the form that LayoutWindow.programs has. */
    property var program: null
    property PixelGrid pixels: PixelGrid {}

    /*! Another program is to be chosen. */
    signal asked
    /*! The place is to stand \a by places further to the right. */
    signal moved(by: int)
    /*! The place is to go. */
    signal deleted

    // Room for a long name on two lines.
    implicitHeight: pixels.snap(Math.max(choose.height, Theme.fontSize * 2.5))

    Icon {
        id: icon
        visible: row.program !== null && row.program.icon !== ""
        y: row.pixels.snap((row.height - height) / 2)
        size: 24
        name: row.program?.icon ?? ""
        picture: row.program?.picture ?? ""
        ratio: row.pixels.ratio
    }
    Label {
        objectName: "program"
        x: icon.visible ? row.pixels.snap(icon.width + 8) : 0
        width: buttons.x - x - 10
        height: row.height
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        color: row.program?.missing ? Theme.warning : Theme.ink
        text: `${row.place + 1}: ` + (row.program?.missing ? qsTr("not installed: %1").arg(row.program.name)
            : row.program?.name ?? qsTr("No program"))
    }
    Row {
        id: buttons
        x: row.pixels.snap(row.width - width)
        y: row.pixels.snap((row.height - height) / 2)
        spacing: 6
        Button {
            id: choose
            objectName: "choose"
            text: qsTr("Program...")
            pixels: row.pixels
            Accessible.name: qsTr("Program for place %1").arg(row.place + 1)
            onClicked: row.asked()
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
