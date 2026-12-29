// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A style for the title to choose, as a small title with its name in it. A ring around it marks the chosen one. */
Choice {
    id: picture

    /*! The style, one of Titles.names(). */
    required property string style

    implicitHeight: pixels.snap(Theme.fontSize + 20)
    ringRadius: 8

    Rectangle {
        id: bar
        anchors.fill: parent
        anchors.margins: picture.pixels.snap(4)
        radius: 4
        color: band.back
        border.width: picture.pixels.line
        border.color: Theme.ink

        TitleBand {
            id: band
            x: picture.pixels.snap(6)
            y: picture.pixels.snap((bar.height - height) / 2)
            width: bar.width - 2 * x
            style: picture.style
            title: picture.name
            pixels: picture.pixels
        }
    }
}
