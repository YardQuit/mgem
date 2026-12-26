// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Shapes

/*!
    A small mark in a window's frame that can be pressed: the close and full
    boxes, the arrows of a scroll bar and the sizer.
*/
MouseArea {
    id: button

    /*! Which mark: "close", "full", "up", "down", "left", "right" or "size". */
    required property string mark
    /*! What the button does, for screen readers. */
    required property string label
    required property PixelGrid pixels
    property color ink: Theme.ink
    property color paper: Theme.paper

    readonly property var strokes: ({
        close: "M2.25 2.25L9.75 9.75M9.75 2.25L2.25 9.75",
        up: "M3.33 7.33L6 4.67L8.67 7.33",
        down: "M3.33 4.67L6 7.33L8.67 4.67",
        left: "M7.33 3.33L4.67 6L7.33 8.67",
        right: "M4.67 3.33L7.33 6L4.67 8.67",
        size: "M9.33 4L4 9.33M9.33 6.67L6.67 9.33"
    })
    readonly property color drawn: pressed ? paper : ink

    Accessible.role: Accessible.Button
    Accessible.name: label

    Rectangle {
        anchors.fill: parent
        anchors.margins: button.pixels.snap(button.width > 20 ? 4 : 1)
        visible: button.pressed
        radius: 4
        color: button.ink
    }

    Shape {
        x: button.pixels.snap((button.width - width) / 2)
        y: button.pixels.snap((button.height - height) / 2)
        width: 12
        height: 12
        visible: button.mark !== "full"
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: button.drawn
            strokeWidth: 1
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: button.strokes[button.mark] ?? "" }
        }
    }

    Rectangle {
        x: button.pixels.snap((button.width - width) / 2)
        y: button.pixels.snap((button.height - height) / 2)
        width: button.pixels.snap(10)
        height: width
        visible: button.mark === "full"
        radius: 2
        color: "transparent"
        border.width: button.pixels.line
        border.color: button.drawn
    }
}
