// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*!
    A line of a page, with a name at the left and what is put in it at the right. A long name takes more lines, and so
    does what is put in it where the page is too narrow. Each of those is as high as the page's \c lineHeight.
*/
Item {
    id: line

    required property Page page
    property string label
    /*! What it is called where the lines around it are not seen, as among what a search finds. */
    property string fullName: label
    /*! Other words to find it by. */
    property string words
    /*!
        Where the settings on the line are: something with \c values and the signal \c changed, as a page has
        them. It is the page itself, unless they are of one thing among several.
    */
    property var source: page
    /*! Whether the line is of use on this computer now. */
    property bool offered: true
    /*! Whether the name is shown as selected, for a moment, as what was searched for. */
    property bool lit: false
    property alias spacing: row.spacing
    /*! How high the row of what is put in it is, or the rows. */
    readonly property alias rows: row.height
    default property alias content: row.data

    visible: offered
    width: page.width
    /*! How wide the line has to be for all that is in it to stand in one row, where that has a width of its own. */
    readonly property real needed: Array.from(row.children)
        .reduce((sum, item) => sum + (item.width > 0 ? item.width + spacing : 0), page.labelWidth - spacing)
    height: Math.max(page.lineHeight, page.pixels.snap(name.y + name.height + 2), row.height)

    Lit { on: line.lit; label: name; x: name.x - 4; y: name.y - 2 }

    Label {
        id: name
        y: line.page.pixels.snap((line.page.lineHeight - height / lineCount) / 2)
        width: line.page.labelWidth - 4
        text: line.label
        color: line.lit ? Theme.accentInk : Theme.ink
        wrapMode: Text.Wrap
    }

    Flow {
        id: row
        x: line.page.labelWidth
        width: parent.width - x
        spacing: 10
    }
}
