// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! Words on paper over a screen that stands still. They do not take the mouse. */
Rectangle {
    id: note

    /*! What it says, as plain text, broken where it is wider than most of what it lies on. */
    property alias text: words.text
    property PixelGrid pixels: PixelGrid {}

    width: pixels.snap(words.width + 24)
    height: pixels.snap(words.implicitHeight + 14)
    radius: 6
    color: Theme.paper
    border.width: pixels.line
    border.color: Theme.ink

    Label {
        id: words
        anchors.centerIn: parent
        width: Math.min(implicitWidth, note.parent.width * 0.8)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
    }
}
