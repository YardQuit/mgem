// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit
import "Drawing.js" as Drawing

/*!
    A box on a page that is moved and sized before it is settled, with a drawing or words in it, or both. It is as large
    as the page. The arrows move the box too, and size it with Shift. With words the box can have any shape.
*/
Item {
    id: placer

    /*! The size of the page in points, [width, height]. */
    required property var size
    /*! Units of length to a point of the page. */
    required property real enlarged
    /*! The drawing in the box, as in Drawing.js, or null. */
    property var drawing: null
    /*! The lines of text in the box. */
    property var lines: []
    /*! Where the box is on the page, [x, y, width, height] in points. */
    property var area: [0, 0, 0, 0]
    property PixelGrid pixels: PixelGrid {}

    /*! The box is where it is to be. */
    signal settled
    /*! It is not wanted. */
    signal refused

    // How many times as wide as high the box stays, or 0.
    readonly property real shape: lines.length ? 0 : drawing?.shape ?? 0
    readonly property var parts: lines.length ? Drawing.parts(area, drawing?.shape ?? 0) : { ink: area, words: null }

    /*! Begins with the box around a place { x, y } on the page. */
    function begin(place: var) {
        area = Drawing.begin(shape || (drawing ? 2 : 4), size, place);
        forceActiveFocus();
    }

    // Moves the box, or with \a sizing its corner, by so many points.
    function push(x: real, y: real, sizing: bool) {
        area = sizing ? Drawing.sized(area, shape, area[0] + area[2] + x, area[1] + area[3] + y, size)
            : Drawing.moved(area, x, y, size);
    }

    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("Your signature, to be moved to its place")

    Keys.onPressed: event => {
        const ways = { [Qt.Key_Left]: [-2, 0], [Qt.Key_Right]: [2, 0], [Qt.Key_Up]: [0, -2], [Qt.Key_Down]: [0, 2] };
        const way = ways[event.key];
        event.accepted = !!way || event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
        if (way)
            push(way[0], way[1], !!(event.modifiers & Qt.ShiftModifier));
        else if (event.accepted)
            settled();
    }

    // Moves what it is for while it is dragged.
    component Handle: MouseArea {
        id: handle
        required property bool sizing
        property point from
        property var before
        preventStealing: true
        onPressed: event => {
            placer.forceActiveFocus();
            from = mapToItem(placer, event.x, event.y);
            before = placer.area;
        }
        onPositionChanged: event => {
            const to = mapToItem(placer, event.x, event.y);
            placer.area = before;
            placer.push((to.x - from.x) / placer.enlarged, (to.y - from.y) / placer.enlarged, sizing);
        }
    }

    Item {
        id: box
        x: placer.area[0] * placer.enlarged
        y: placer.area[1] * placer.enlarged
        width: placer.area[2] * placer.enlarged
        height: placer.area[3] * placer.enlarged

        Ink {
            readonly property var part: placer.parts.ink ?? [0, 0, 0, 0]
            x: (part[0] - placer.area[0]) * placer.enlarged
            y: (part[1] - placer.area[1]) * placer.enlarged
            width: part[2] * placer.enlarged
            height: part[3] * placer.enlarged
            strokes: placer.drawing?.strokes ?? []
            pen: Drawing.pen(part) * placer.enlarged
        }
        // As large as it fits, as append.py has it.
        Text {
            readonly property var part: placer.parts.words ?? [0, 0, 0, 0]
            x: (part[0] - placer.area[0]) * placer.enlarged
            y: (part[1] - placer.area[1] + part[3] / 2) * placer.enlarged - height * scale / 2
            scale: Math.min(part[2] * placer.enlarged / Math.max(1, width),
                part[3] * placer.enlarged / Math.max(1, height))
            transformOrigin: Item.TopLeft
            visible: placer.lines.length > 0
            text: placer.lines.join("\n")
            textFormat: Text.PlainText
            color: "black"
            font.family: "Sans"
            font.pixelSize: 40
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -placer.pixels.line * 4
            color: "#285078b4"
            border.width: placer.pixels.line
            border.color: "black"
        }
        // A small box is taken hold of beside it too.
        Handle {
            anchors.fill: parent
            anchors.margins: -8
            sizing: false
            cursorShape: Qt.SizeAllCursor
        }
        Rectangle {
            anchors.centerIn: corner
            width: placer.pixels.snap(10)
            height: width
            color: "black"
        }
        Handle {
            id: corner
            x: parent.width - width / 2
            y: parent.height - height / 2
            width: 26
            height: 26
            sizing: true
            cursorShape: Qt.SizeFDiagCursor
        }
    }

    Row {
        readonly property real below: box.y + box.height + 20
        x: placer.pixels.snap(Math.max(0, Math.min(placer.width - width, box.x)))
        y: placer.pixels.snap(below + height <= placer.height ? below : Math.max(0, box.y - height - 16))
        spacing: 10
        Button {
            objectName: "place"
            text: qsTr("Put it here")
            primary: true
            pixels: placer.pixels
            onClicked: placer.settled()
        }
        Button { objectName: "refuse"; text: qsTr("Cancel"); pixels: placer.pixels; onClicked: placer.refused() }
    }
}
