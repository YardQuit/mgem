// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! The place of a stack without windows, on the desktop: its outline, and what comes there. Clicks go through it. */
Item {
    id: empty

    /*! The key that makes and takes away a stack, as it is shown to people, or empty. */
    property string key: ""
    property PixelGrid pixels: PixelGrid {}

    Rectangle {
        anchors.fill: parent
        radius: Theme.corner
        color: "transparent"
        border.width: empty.pixels.line
        border.color: Theme.ink
        opacity: 0.6
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(words.implicitWidth + 36, parent.width - 16)
        height: words.height + 20
        radius: Theme.corner
        color: Theme.paper
        border.width: empty.pixels.line
        border.color: Theme.ink

        Label {
            id: words
            objectName: "words"
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 16)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: qsTr("The next window begins a stack here.")
                + (empty.key === "" ? "" : "\n" + qsTr("%1 takes the stack away.").arg(empty.key))
        }
    }
}
