// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*!
    The title of a stack in the picture of a layout: a part for each program, as mgem-frame draws it on the desktop.
    Without room for that a line stands for each, thick for the one in front, as for a stack without title bars.
*/
Item {
    id: band

    /*! What is in each part: the name of the program. */
    property var names: []
    /*! The number of the one in front. */
    property int front: 0
    /*! Whether the stack is the chosen window of the picture. */
    property bool chosen: false
    /*! The colour of the lines that stand for the programs. */
    property color ink: Theme.ink
    /*! Whether there are only lines, however wide it is. */
    property bool ruler: false
    property PixelGrid pixels: PixelGrid {}

    /*! The part with this number was clicked. */
    signal pressed(index: int)
    /*! It was clicked twice. */
    signal asked

    readonly property int count: names.length
    readonly property bool lines: ruler || width < Theme.fontSize * 9
    // As in Measures.hpp of mgem-frame: equal parts, but the one in front keeps more room where they get narrow.
    readonly property real wide: count > 1 ? Math.max(width / count, Math.min(Theme.fontSize * 8, width / 2)) : width
    readonly property real other: count > 1 ? (width - wide) / (count - 1) : 0
    // Of a line and the gap after it.
    readonly property real gap: pixels.snap(count > 6 ? 2 : 4)
    readonly property real step: (width - 12 + gap) / Math.max(1, count)

    // Where a part begins, or after the last one where that ends.
    function start(index: int): real {
        return pixels.snap(lines ? 6 + index * step : index * other + (index > front ? wide - other : 0));
    }

    Repeater {
        model: band.count
        Item {
            id: part
            required property int index
            readonly property bool front: index === band.front
            readonly property string name: band.names[index] ?? ""
            x: band.start(index)
            width: Math.max(band.pixels.line, band.start(index + 1) - x - (band.lines ? band.gap : 0))
            height: band.height
            clip: true

            Rectangle {
                visible: band.lines
                y: band.pixels.snap((parent.height - height) / 2)
                width: parent.width
                height: part.front ? band.pixels.snap(5) : band.pixels.line
                color: band.ink
            }
            TitleBand {
                visible: !band.lines && part.front && band.chosen
                x: 6
                y: band.pixels.snap((parent.height - height) / 2)
                width: parent.width - 12
                style: "lines"
                title: part.name
                pixels: band.pixels
            }
            Label {
                objectName: "part" + part.index
                visible: !band.lines && !(part.front && band.chosen) && part.width >= Theme.fontSize * 3
                x: band.pixels.snap((part.width - width) / 2)
                y: band.pixels.snap((parent.height - height) / 2)
                width: Math.min(implicitWidth, part.width - 8)
                text: part.name
                elide: Text.ElideRight
                color: part.front ? Theme.ink : Theme.dim
                font.weight: part.front ? Font.DemiBold : Font.Normal
            }
            Rectangle {
                visible: !band.lines && part.index + 1 < band.count
                x: parent.width - width
                width: band.pixels.line
                height: parent.height
                color: Theme.ink
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: mouse => {
            let index = 0;
            while (index + 1 < band.count && mouse.x >= band.start(index + 1))
                index += 1;
            band.pressed(index);
        }
        onDoubleClicked: band.asked()
    }
}
