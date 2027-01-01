// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    The name of a part of a window: large letters on a band as wide as the part, so that it is found while scrolling.
    What only names the thing that is shown, such as a chosen file, is a Label in bold.
*/
Item {
    id: headline

    property alias text: name.text
    /*! Whether the name is shown as selected, as what was searched for. */
    property bool lit: false
    property PixelGrid pixels: PixelGrid {}

    implicitHeight: pixels.snap(name.height + 10)

    Accessible.role: Accessible.Heading
    Accessible.name: text

    Rectangle {
        anchors.fill: parent
        radius: 6
        color: Qt.alpha(Theme.ink, 0.1)
    }
    Lit { on: headline.lit; label: name; x: name.x - 4; y: name.y - 2 }
    Label {
        id: name
        x: 8
        y: headline.pixels.snap((headline.height - height) / 2)
        width: parent.width - 2 * x
        color: headline.lit ? Theme.accentInk : Theme.ink
        elide: Text.ElideRight
        font.bold: true
        font.pixelSize: Math.round(Theme.fontSize * 1.25)
    }
}
