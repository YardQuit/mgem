// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! A picture with what was put on it, as Marks.js has it, but uncut. */
Item {
    id: marked

    /*! The picture, as a URI. */
    property alias source: image.source
    /*! Its width and height in pixels. */
    required property var size
    required property var marks
    /*! Units of length to one pixel of the picture. */
    property real enlarged: 1
    /*! Whether there are only the marks, to lie over a picture. */
    property bool bare: false
    /*! Whether the picture has been read. */
    readonly property bool ready: image.status === Image.Ready

    width: size[0] * enlarged
    height: size[1] * enlarged

    // What can be seen through is on white.
    Rectangle { anchors.fill: parent; visible: !marked.bare; antialiasing: false; color: "white" }

    Image {
        id: image
        anchors.fill: parent
        cache: false
        asynchronous: true
        // Pixels are to be seen as such when they are much enlarged.
        smooth: marked.enlarged < 4
        mipmap: marked.enlarged < 1
    }

    Repeater {
        model: marked.marks.filter(mark => mark.kind !== "cut")

        Item {
            id: one
            required property var modelData
            anchors.fill: parent

            Ink {
                anchors.fill: parent
                visible: one.modelData.kind === "line"
                strokes: visible ? one.modelData.lines.map(line =>
                    line.map(([x, y]) => [x / marked.size[0], y / marked.size[1]])) : []
                colour: one.modelData.colour ?? "black"
                pen: (one.modelData.width ?? 1) * marked.enlarged
            }
            MarkText {
                visible: one.modelData.kind === "text"
                x: (one.modelData.place?.[0] ?? 0) * marked.enlarged
                y: (one.modelData.place?.[1] ?? 0) * marked.enlarged
                text: one.modelData.text ?? ""
                color: one.modelData.colour ?? "black"
                size: (one.modelData.size ?? 1) * marked.enlarged
            }
            Rectangle {
                readonly property var part: one.modelData.part ?? [0, 0, 0, 0]
                visible: one.modelData.kind === "cover"
                x: part[0] * marked.enlarged
                y: part[1] * marked.enlarged
                width: part[2] * marked.enlarged
                height: part[3] * marked.enlarged
                // Every pixel of it is covered, and none by half.
                antialiasing: false
                color: "#000000"
            }
        }
    }
}
