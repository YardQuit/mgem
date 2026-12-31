// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! Colours side by side, of which one is chosen, with the mouse or the arrows. */
GridView {
    id: grid

    /*! The colours, each with its \c colour and its \c name, as Palettes.js has them. */
    property var colours: []
    /*! The chosen one, as "#rrggbb". */
    property string chosen
    property PixelGrid pixels: PixelGrid {}

    /*! Another \a colour was chosen. */
    signal picked(colour: string)
    /*! The menu of the chosen one is to open, at a place in the grid. */
    signal menuRequested(x: real, y: real)

    model: colours
    cellWidth: pixels.snap(Theme.fontSize * 3)
    cellHeight: cellWidth
    clip: true
    activeFocusOnTab: true
    boundsBehavior: Flickable.StopAtBounds
    currentIndex: colours.findIndex(one => one.colour === chosen)
    Accessible.role: Accessible.List
    Accessible.name: qsTr("Colours")

    /*! Chooses the colour a page further down, or up with \a by -1. Returns whether there is another. */
    function page(by: int): bool {
        const columns = Math.max(1, Math.floor(width / cellWidth));
        const next = PageKeys.further(currentIndex, by * PageKeys.rows(height, cellHeight) * columns, count);
        if (next < 0 || next === currentIndex)
            return false;
        picked(colours[next].colour);
        return true;
    }

    Keys.onPressed: event => {
        const row = Math.max(1, Math.floor(width / cellWidth));
        const by = { [Qt.Key_Left]: -1, [Qt.Key_Right]: 1, [Qt.Key_Up]: -row, [Qt.Key_Down]: row }[event.key];
        const next = colours[currentIndex + by];
        if (by === undefined)
            return;
        event.accepted = true;
        if (next)
            picked(next.colour);
    }

    delegate: Item {
        id: cell
        required property var modelData
        required property int index
        readonly property bool chosen: index === grid.currentIndex
        width: grid.cellWidth
        height: grid.cellHeight
        Accessible.role: Accessible.ListItem
        Accessible.name: [modelData.colour, modelData.name].filter(text => text).join(" ")
        Accessible.selected: chosen
        Accessible.onPressAction: grid.picked(modelData.colour)

        // Around the chosen one, broader while the grid has the keyboard.
        Rectangle {
            anchors.fill: parent
            visible: cell.chosen
            radius: 7
            color: "transparent"
            border.width: grid.pixels.line * (grid.activeFocus ? 2 : 1)
            border.color: Theme.ink
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: grid.pixels.snap(5)
            radius: 4
            color: cell.modelData.colour
            border.width: grid.pixels.line
            border.color: Theme.ink
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: event => {
                grid.forceActiveFocus();
                grid.picked(cell.modelData.colour);
                if (event.button === Qt.RightButton)
                    grid.menuRequested(cell.x + event.x - grid.contentX, cell.y + event.y - grid.contentY);
            }
        }
    }
}
