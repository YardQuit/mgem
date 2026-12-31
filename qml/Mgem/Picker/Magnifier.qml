// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import Mgem.Toolkit
import "ColourForms.js" as ColourForms

/*!
    Chooses the colour of a pixel of a screen that stands still. A glass beside the pointer shows the pixels around it,
    enlarged, and how the colour is written. The arrows move by one pixel, with Shift by ten.
*/
Item {
    id: magnifier

    /*! The path of a file with the pixels of the screen, as a binary PPM, or empty until it is there. */
    property string file
    /*! The size of the screen in pixels, [width, height]. */
    required property var size
    /*! Whether this screen is the one that the keyboard is for, so that the glass is seen without the mouse. */
    property bool used: false
    /*! How the colour is written, as ColourForms has it. */
    property string form: "hex"
    property PixelGrid pixels: PixelGrid {}

    /*! This colour was chosen, as "#rrggbb". */
    signal chosen(colour: string)
    /*! None is wanted. */
    signal abandoned

    /*! The pixel that is looked at, [x, y]. */
    property var place: [size[0] >> 1, size[1] >> 1]
    readonly property string colour: colourAt(place[0], place[1])

    readonly property int across: 13
    readonly property real cell: pixels.snap(11)

    // The bytes of the file, and where the pixels begin in it.
    readonly property var bytes: view.loaded ? new Uint8Array(view.data()) : new Uint8Array(0)
    readonly property int start: bytes.length - size[0] * size[1] * 3

    /*! Returns the colour of a pixel, or an empty text beside the screen. */
    function colourAt(x: int, y: int): string {
        if (start <= 0 || x < 0 || y < 0 || x >= size[0] || y >= size[1])
            return "";
        const at = start + (y * size[0] + x) * 3;
        return "#" + [0, 1, 2].map(part => bytes[at + part].toString(16).padStart(2, "0")).join("");
    }

    function go(x: real, y: real) {
        place = [Math.max(0, Math.min(size[0] - 1, Math.floor(x))), Math.max(0, Math.min(size[1] - 1, Math.floor(y)))];
    }

    function take() {
        if (colour !== "")
            chosen(colour);
    }

    focus: true
    Accessible.role: Accessible.Pane
    Accessible.name: qsTr("Choose a colour of the screen")
    Accessible.description: colour
    Keys.onPressed: event => {
        const way = {
            [Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1]
        }[event.key];
        const step = event.modifiers & Qt.ShiftModifier ? 10 : 1;
        if (way)
            go(place[0] + way[0] * step, place[1] + way[1] * step);
        else if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key))
            take();
        else if (event.key === Qt.Key_Escape)
            abandoned();
        else
            return;
        event.accepted = true;
    }

    FileView { id: view; path: magnifier.file }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.CrossCursor
        onPositionChanged: event => magnifier.go(event.x * magnifier.pixels.ratio, event.y * magnifier.pixels.ratio)
        onClicked: event => {
            if (event.button === Qt.RightButton) {
                magnifier.abandoned();
                return;
            }
            magnifier.go(event.x * magnifier.pixels.ratio, event.y * magnifier.pixels.ratio);
            magnifier.take();
        }
    }

    Rectangle {
        id: glass
        objectName: "glass"
        readonly property real pointX: magnifier.place[0] / magnifier.pixels.ratio
        readonly property real pointY: magnifier.place[1] / magnifier.pixels.ratio
        // Beside the pointer, on the side that has room.
        x: magnifier.pixels.snap(pointX + 24 + width < parent.width ? pointX + 24 : pointX - 24 - width)
        y: magnifier.pixels.snap(pointY + 24 + height < parent.height ? pointY + 24 : pointY - 24 - height)
        width: magnifier.pixels.snap(Math.max(grid.width, words.implicitWidth + 16) + 2 * grid.y)
        height: magnifier.pixels.snap(words.y + words.height + 10)
        visible: magnifier.colour !== "" && (area.containsMouse || magnifier.used)
        radius: 7
        color: Theme.paper
        border.width: magnifier.pixels.line
        border.color: Theme.ink

        Grid {
            id: grid
            x: magnifier.pixels.snap((parent.width - width) / 2)
            y: magnifier.pixels.snap(8)
            columns: magnifier.across

            Repeater {
                model: magnifier.across * magnifier.across
                Rectangle {
                    required property int index
                    readonly property int half: magnifier.across >> 1
                    width: magnifier.cell
                    height: magnifier.cell
                    antialiasing: false
                    color: magnifier.colourAt(magnifier.place[0] + index % magnifier.across - half,
                        magnifier.place[1] + Math.floor(index / magnifier.across) - half) || Theme.dim
                }
            }
        }
        // Around the pixel, dark in light, so that one of them is seen on anything.
        Rectangle {
            readonly property int half: magnifier.across >> 1
            x: grid.x + half * magnifier.cell - 2 * magnifier.pixels.line
            y: grid.y + half * magnifier.cell - 2 * magnifier.pixels.line
            width: magnifier.cell + 4 * magnifier.pixels.line
            height: width
            color: "transparent"
            border.width: magnifier.pixels.line
            border.color: "#ffffff"
            Rectangle {
                anchors.fill: parent
                anchors.margins: magnifier.pixels.line
                color: "transparent"
                border.width: magnifier.pixels.line
                border.color: "#000000"
            }
        }
        Label {
            id: words
            objectName: "words"
            x: magnifier.pixels.snap((parent.width - width) / 2)
            y: magnifier.pixels.snap(grid.y + grid.height + 8)
            text: magnifier.colour ? ColourForms.written(magnifier.colour, magnifier.form) : ""
        }
    }
}
