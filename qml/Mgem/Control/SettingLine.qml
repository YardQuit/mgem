// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A line of a page, with a name at the left and what is put in it at the right. */
Item {
    id: line

    required property Page page
    property string label
    property alias spacing: row.spacing
    default property alias content: row.data

    width: page.width
    height: page.pixels.snap(Theme.fontSize + 14)

    Label {
        y: line.page.pixels.snap((parent.height - height) / 2)
        width: line.page.labelWidth - 4
        text: line.label
        elide: Text.ElideRight
    }

    Row {
        id: row
        x: line.page.labelWidth
        width: parent.width - x
        height: parent.height
        spacing: 10
    }
}
