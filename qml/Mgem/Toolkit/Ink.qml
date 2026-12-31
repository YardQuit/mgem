// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Shapes

/*! Lines drawn by hand, over all of this item. */
Shape {
    id: ink

    /*! The lines, each a list of places [x, y] that are parts of the item, from 0 to 1. */
    property var strokes: []
    /*! How wide the pen is. */
    property real pen: 1
    property color colour: "black"

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeColor: ink.colour
        strokeWidth: ink.pen
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        PathMultiline {
            paths: ink.strokes.map(line => line.map(([x, y]) => Qt.point(x * ink.width, y * ink.height)))
        }
    }
}
