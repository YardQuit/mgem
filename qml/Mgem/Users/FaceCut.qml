// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Mgem.Pictures
import Mgem.Toolkit
import "Square.js" as Square

/*! A picture with a square to move over it, and below it what is in the square, in the sizes that it is shown in. */
FocusScope {
    id: cut

    /*! The picture, by its URI. */
    property string uri
    /*! The square, as Square.js has it, or null until the picture is read. */
    property var square: null
    property PixelGrid pixels: PixelGrid {}

    /*! The \a square is to be another. */
    signal changed(square: var)
    /*! The square is to be used. */
    signal used
    /*! The picture cannot be shown, for the reason in \a words. */
    signal failed(words: string)

    readonly property var want: ({ uri: uri, width: 1200, height: 1200 })
    readonly property var picture: reader.result(want)
    onPictureChanged: {
        if (picture?.problem)
            failed(picture.problem);
        else if (picture)
            changed(Square.whole(picture.height / picture.width));
    }

    function move(across: int, down: int) {
        if (square)
            changed(Square.placed(square, square.x + across * square.side / 20, square.y + down * square.side / 20));
    }

    function size(by: real) {
        if (square)
            changed(Square.sized(square, by));
    }

    Keys.onLeftPressed: move(-1, 0)
    Keys.onRightPressed: move(1, 0)
    Keys.onUpPressed: move(0, -1)
    Keys.onDownPressed: move(0, 1)
    Keys.onReturnPressed: event => {
        if (!event.isAutoRepeat)
            used();
    }
    Keys.onPressed: event => {
        event.accepted = event.text === "+" || event.text === "-";
        if (event.accepted)
            size(event.text === "+" ? 1.1 : 1 / 1.1);
    }

    PictureReader {
        id: reader
        folder: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-users"
        wanted: [cut.want]
    }

    // A part of the picture, as large as it is itself when all of it is shown so wide.
    component Part: Item {
        id: part
        property real whole
        property real fromLeft: cut.square.x
        property real fromTop: cut.square.y
        clip: true
        Image {
            x: -part.fromLeft * part.whole
            y: -part.fromTop * part.whole
            width: part.whole
            height: part.whole * cut.square.aspect
            source: cut.picture?.file ?? ""
            mipmap: true
        }
    }
    component Edge: Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: cut.pixels.line
        border.color: Theme.ink
    }

    Loader {
        anchors { fill: parent; margins: 18; bottomMargin: 8 }
        active: cut.square !== null && !!cut.picture?.file
        sourceComponent: Item {
            id: all
            Item {
                id: area
                objectName: "area"
                readonly property real most: all.height - small.height - 10
                width: cut.pixels.snap(Math.max(1, Math.min(all.width, most / cut.square.aspect)))
                height: cut.pixels.snap(width * cut.square.aspect)
                x: cut.pixels.snap((all.width - width) / 2)

                Part { anchors.fill: parent; whole: area.width; fromLeft: 0; fromTop: 0 }
                Rectangle { anchors.fill: parent; color: Theme.paper; opacity: 0.65 }
                Edge {}
                Part {
                    objectName: "square"
                    x: cut.pixels.snap(cut.square.x * area.width)
                    y: cut.pixels.snap(cut.square.y * area.width)
                    width: cut.pixels.snap(cut.square.side * area.width)
                    height: width
                    whole: area.width
                    Edge { border.width: 2 }
                }
                MouseArea {
                    anchors.fill: parent
                    // Where in the square it was taken hold of. Beside it, it comes to the pointer first.
                    property real across
                    property real down
                    function place(x: real, y: real) {
                        cut.changed(Square.placed(cut.square, x / area.width - across, y / area.width - down));
                    }
                    onPressed: event => {
                        cut.forceActiveFocus();
                        across = event.x / area.width - cut.square.x;
                        down = event.y / area.width - cut.square.y;
                        if (Math.min(across, down) < 0 || Math.max(across, down) > cut.square.side)
                            across = down = cut.square.side / 2;
                        place(event.x, event.y);
                    }
                    onPositionChanged: event => place(event.x, event.y)
                    onDoubleClicked: cut.used()
                    onWheel: event => cut.size(event.angleDelta.y > 0 ? 1.1 : 1 / 1.1)
                }
            }
            Row {
                id: small
                y: all.height - height
                spacing: 14
                Repeater {
                    model: [64, 40, 24]
                    Part {
                        required property int modelData
                        y: 64 - height
                        width: modelData
                        height: modelData
                        whole: modelData / cut.square.side
                        Edge {}
                    }
                }
            }
        }
    }
}
