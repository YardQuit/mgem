// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A line of a page, with a name at the left and what is put in it at the right. */
Item {
    id: line

    required property Page page
    property string label
    /*! What it is called where the lines around it are not seen, as among what a search finds. */
    property string fullName: label
    /*! Other words to find it by. */
    property string words
    /*! Whether the line is of use on this computer now. */
    property bool offered: true
    /*! Whether the name is shown dark, for a moment, as what was searched for. */
    property bool lit: false
    property alias spacing: row.spacing
    /*! How wide the line has to be for all that is in it, where that has a width of its own. */
    readonly property real needed: page.labelWidth + row.implicitWidth
    default property alias content: row.data

    visible: offered
    width: page.width
    height: page.pixels.snap(Theme.fontSize + 14)

    Lit { on: line.lit; label: name; x: name.x - 4; y: name.y - 2 }

    Label {
        id: name
        y: line.page.pixels.snap((parent.height - height) / 2)
        width: line.page.labelWidth - 4
        text: line.label
        color: line.lit ? Theme.paper : Theme.ink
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
