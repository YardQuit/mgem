// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*!
    The names of the columns above a detailed list. A click on one sorts by it. It has
    no height while the list is shown in another way.
*/
Item {
    id: columns

    /*! The list below. */
    required property FileGrid grid
    /*! What the list is sorted by: "name", "size" or "date". */
    property string order: "name"

    /*! A column was clicked. */
    signal orderRequested(order: string)

    readonly property real end: grid.leftMargin + grid.cellWidth

    visible: grid.fileView === "details"
    implicitHeight: visible ? grid.pixels.snap(Theme.smallFontSize + 14) : 0

    component Column: Item {
        id: column
        required property string order
        required property string text
        property bool atRight: true

        objectName: "column-" + order
        height: columns.height
        visible: width > 0

        Accessible.role: Accessible.ColumnHeader
        Accessible.name: text
        Accessible.onPressAction: columns.orderRequested(order)

        Label {
            x: column.atRight ? parent.width - width - 8 : 0
            y: columns.grid.pixels.snap((parent.height - height) / 2)
            text: (columns.order === column.order ? "* " : "") + column.text
            font.pixelSize: Theme.smallFontSize
        }

        MouseArea {
            anchors.fill: parent
            onClicked: columns.orderRequested(column.order)
        }
    }

    Column {
        order: "name"
        text: qsTr("Name")
        atRight: false
        x: columns.grid.leftMargin + columns.grid.nameLeft
        width: columns.end - columns.grid.sizeWidth - columns.grid.dateWidth - x
    }

    Column {
        order: "size"
        text: qsTr("Size")
        x: columns.end - columns.grid.dateWidth - width
        width: columns.grid.sizeWidth
    }

    Column {
        order: "date"
        text: qsTr("Changed")
        x: columns.end - width
        width: columns.grid.dateWidth
    }

    Rectangle {
        y: parent.height - height
        width: parent.width
        height: columns.grid.pixels.line
        color: Theme.ink
    }
}
