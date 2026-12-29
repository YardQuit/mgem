// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A colour to choose, as a round patch. A ring around it marks the chosen one. */
Choice {
    id: dot

    property color colour

    implicitWidth: pixels.snap(Theme.fontSize + 14)
    implicitHeight: implicitWidth
    ringRadius: width / 2

    Rectangle {
        anchors.fill: parent
        anchors.margins: dot.pixels.snap(4)
        radius: width / 2
        color: dot.colour
        border.width: dot.pixels.line
        border.color: Theme.ink

        // One that lets everything through is crossed out, or it would look like white.
        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: dot.pixels.line
            visible: dot.colour.a === 0
            rotation: -45
            antialiasing: true
            color: Theme.ink
        }
    }
}
