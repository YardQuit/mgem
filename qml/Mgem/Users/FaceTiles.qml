// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! The pictures that an account can have, to choose one of: the letters, MGEM's drawings and a file. */
FocusScope {
    id: tiles

    /*! Which is lit: a name of Faces.js, an empty text for the letters, or "file". */
    property string chosen
    /*! The name that the letters are of. */
    property string name
    /*! The picture that the account has now, as Faces.icon takes it, or null. */
    property var face: null
    property PixelGrid pixels: PixelGrid {}

    /*! Another one, \a value, is to be lit. */
    signal picked(value: string)
    /*! The lit one is to be used. */
    signal used

    readonly property var values: ["", ...Faces.names(), "file"]
    readonly property real wide: pixels.snap(Theme.fontSize * 6)
    readonly property real high: pixels.snap(48 + Theme.fontSize * 1.4 + 14)
    readonly property int columns: Math.max(1, Math.min(5, Math.floor(width / wide)))

    function go(by: int) {
        const next = values.indexOf(chosen) + by;
        if (next >= 0 && next < values.length)
            picked(values[next]);
    }

    Keys.onLeftPressed: go(-1)
    Keys.onRightPressed: go(1)
    Keys.onUpPressed: go(-columns)
    Keys.onDownPressed: go(columns)
    Keys.onReturnPressed: event => {
        if (!event.isAutoRepeat)
            used();
    }

    Flickable {
        id: view
        anchors { fill: parent; topMargin: 14; bottomMargin: 6 }
        clip: true
        contentHeight: grid.height
        boundsBehavior: Flickable.StopAtBounds
        // Keeps the lit one in view.
        readonly property real litAt: Math.floor(tiles.values.indexOf(tiles.chosen) / tiles.columns) * tiles.high
        onLitAtChanged: contentY = Math.max(0, litAt + tiles.high - height, Math.min(contentY, litAt))

        Grid {
            id: grid
            x: tiles.pixels.snap((view.width - width) / 2)
            columns: tiles.columns

            Repeater {
                model: tiles.values

                Item {
                    id: tile
                    required property string modelData
                    readonly property bool lit: modelData === tiles.chosen
                    readonly property string title: modelData === "file" ? qsTr("A file...") : Faces.title(modelData)
                    // An own picture stands for the file that it came from.
                    readonly property var shown: modelData !== "file" ? Faces.icon({ drawing: modelData }, tiles.name)
                        : tiles.face?.picture && !tiles.face.drawing ? Faces.icon(tiles.face, tiles.name)
                        : { icon: "image-x-generic", picture: "" }
                    objectName: "tile-" + modelData
                    width: tiles.wide
                    height: tiles.high

                    Accessible.role: Accessible.RadioButton
                    Accessible.name: title
                    Accessible.checked: lit

                    SelectionFill {
                        anchors.fill: parent
                        visible: tile.lit
                        pixels: tiles.pixels
                    }
                    Icon {
                        x: tiles.pixels.snap((parent.width - width) / 2)
                        y: 6
                        name: tile.shown.icon
                        picture: tile.shown.picture
                        ratio: tiles.pixels.ratio
                    }
                    Label {
                        y: 58
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: tile.title
                        color: tile.lit ? Theme.accentInk : Theme.ink
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            tiles.forceActiveFocus();
                            tiles.picked(tile.modelData);
                        }
                        onDoubleClicked: tiles.used()
                    }
                }
            }
        }
    }
}
