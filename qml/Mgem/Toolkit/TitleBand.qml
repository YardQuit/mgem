// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import "Titles.js" as Titles

/*!
    What is between the boxes of a title: the pattern of a style with the name in its middle. What it lies
    on is to have the colour \l back, and marks beside it the colour \l front.
*/
Item {
    id: band

    /*! One of Titles.names(). */
    required property string style
    required property PixelGrid pixels
    property string title
    /*! A mark before the name, in the accent whatever the style and also in a window that is not in use. */
    property string tag
    /*! Whether it is the title of the window in use. That of another has no style. */
    property bool focused: true

    readonly property var colours: Titles.colours(style)
    /*! Colour of the bar. */
    readonly property color back: focused ? Theme[colours.back] : Theme.paper
    /*! Colour of the marks on the bar. */
    readonly property color front: focused ? Theme[colours.front] : Theme.ink

    readonly property var pattern: Titles.pattern(style, pixels.ratio, Theme.accentFaint)
    readonly property color pen: Theme[colours.pen]

    implicitHeight: pattern.height / pixels.ratio

    // One unit is a pixel in here, so that the tile is shown as it was drawn.
    Image {
        objectName: "tile"
        visible: band.focused && band.pattern.tile !== null
        width: Math.round(band.width * band.pixels.ratio)
        height: band.pattern.height
        scale: 1 / band.pixels.ratio
        transformOrigin: Item.TopLeft
        smooth: false
        fillMode: Image.Tile
        horizontalAlignment: Image.AlignLeft
        verticalAlignment: Image.AlignTop
        // Qt has it ready a frame later, so it is loaded before the window is in use, in the colours it has then.
        source: band.pattern.tile ? "data:image/x-portable-pixmap," + encodeURIComponent(
            Titles.picture(band.pattern, String(band.pen), String(Theme[band.colours.back]))) : ""
        Accessible.ignored: true
    }

    Repeater {
        model: band.focused ? band.pattern.lines : []
        Rectangle {
            required property var modelData
            y: modelData.y / band.pixels.ratio
            width: band.width
            height: modelData.height / band.pixels.ratio
            color: band.pen
        }
    }

    Rectangle {
        // What the mark and the space round it take of the name's place.
        readonly property real marked: band.tag !== "" ? mark.width + 8 : 0

        x: band.pixels.snap((band.width - width) / 2)
        width: Math.min(band.width, band.pixels.snap(Math.ceil(name.implicitWidth) + marked + 25))
        height: band.height
        visible: band.title !== "" || band.tag !== ""
        color: band.back

        SelectionFill {
            id: mark
            objectName: "titleTag"
            x: 12
            width: Math.min(Math.max(0, band.width - 24), band.pixels.snap(Math.ceil(markText.implicitWidth) + 10))
            height: parent.height
            visible: band.tag !== ""
            pixels: band.pixels
            // On a bar in the accent a line is what sets it off.
            readonly property bool alike: Qt.colorEqual(band.back, Theme.accent)
            border.width: alike || Theme.accentFaint ? band.pixels.line : 0
            border.color: alike ? Theme.accentInk : Theme.ink

            Label {
                id: markText
                objectName: "tagText"
                x: 5
                y: band.pixels.snap((parent.height - height) / 2)
                width: parent.width - 10
                text: band.tag
                elide: Text.ElideMiddle
                color: Theme.accentInk
                font.weight: Font.DemiBold
            }
        }

        Label {
            id: name
            objectName: "titleText"
            x: 12 + parent.marked
            y: band.pixels.snap((parent.height - height) / 2)
            width: Math.max(0, parent.width - 24 - parent.marked)
            // Without room it would draw its dots beside the mark.
            visible: width > 0
            text: band.title
            elide: Text.ElideMiddle
            color: band.focused ? band.front : Theme.dim
            font.weight: band.focused ? Font.DemiBold : Font.Normal
        }
    }
}
