// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Hyprland
import Mgem.Toolkit

/*! A screen or a window to choose from: its small picture, or the icon of its program, with two lines under that. */
Item {
    id: tile

    /*! The name of the screen, or empty for a window, which has an \c address. */
    property string screenName
    property string address
    /*! The two lines. The second can be empty. */
    property string name
    property string detail
    /*! The icon where there is no picture, as Icon has both. */
    property string icon: "application-x-executable"
    property string iconPicture
    property bool marked: false
    property PixelGrid pixels: PixelGrid {}

    /*! It was clicked. */
    signal clicked

    readonly property color ink: marked ? Theme.accentInk : Theme.ink
    readonly property real lineHeight: Theme.fontSize * 1.4

    Accessible.role: Accessible.ListItem
    Accessible.name: detail ? name + ", " + detail : name
    Accessible.selected: marked

    SelectionFill {
        x: 4
        y: 4
        width: tile.pixels.snap(parent.width - 8)
        height: tile.pixels.snap(parent.height - 8)
        visible: tile.marked
        radius: 6
        pixels: tile.pixels
        border.width: 2
    }

    Item {
        id: place
        x: 12
        y: 12
        width: tile.width - 24
        height: tile.height - 24 - 2 * tile.lineHeight - 6

        SmallPicture {
            id: small
            anchors.centerIn: parent
            screenName: tile.screenName
            address: tile.address
            room: Qt.size(place.width, place.height)
        }
        Rectangle {
            anchors.fill: small
            visible: small.there
            color: "transparent"
            border.width: tile.pixels.line
            border.color: tile.ink
        }
        Icon {
            objectName: "icon"
            x: tile.pixels.snap((parent.width - width) / 2)
            y: tile.pixels.snap((parent.height - height) / 2)
            visible: !small.there
            name: tile.icon
            picture: tile.iconPicture
            ratio: tile.pixels.ratio
        }
    }

    component Line: Label {
        x: 10
        width: tile.width - 20
        height: tile.lineHeight
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        color: tile.ink
    }
    Line { y: place.y + place.height + 6; text: tile.name }
    Line { y: place.y + place.height + 6 + tile.lineHeight; text: tile.detail; font.pixelSize: Theme.smallFontSize }

    MouseArea {
        anchors.fill: parent
        onClicked: tile.clicked()
    }
}
