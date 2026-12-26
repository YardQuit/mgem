// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! The fonts on this computer, each with a few letters of it. */
ListView {
    id: list

    /*! The font in use. */
    property string font
    /*! The names of the fonts. */
    property var fonts: Qt.fontFamilies()
    property PixelGrid pixels: PixelGrid {}

    /*! The font \a name was asked for. */
    signal chosen(name: string)

    /*! Selects the font in use and brings it into view. */
    function showCurrent() {
        currentIndex = fonts.indexOf(font);
        positionViewAtIndex(Math.max(0, currentIndex), ListView.Center);
        forceActiveFocus();
    }

    model: fonts.length
    currentIndex: -1
    // The bars of the window scroll; dragging does not.
    acceptedButtons: Qt.NoButton
    boundsBehavior: Flickable.StopAtBounds
    highlightMoveDuration: 0
    keyNavigationEnabled: true

    Accessible.role: Accessible.List

    Keys.onReturnPressed: if (currentIndex >= 0) chosen(fonts[currentIndex])
    Keys.onSpacePressed: if (currentIndex >= 0) chosen(fonts[currentIndex])

    delegate: Rectangle {
        id: row
        required property int index
        readonly property string name: list.fonts[index] ?? ""
        readonly property bool lit: ListView.isCurrentItem
        readonly property color ink: lit ? Theme.paper : Theme.ink

        objectName: "font" + index
        width: list.width
        height: list.pixels.snap(Theme.fontSize + 16)
        color: lit ? Theme.ink : Theme.paper

        Accessible.role: Accessible.ListItem
        Accessible.name: name
        Accessible.selected: lit

        Label {
            x: 18
            y: list.pixels.snap((row.height - height) / 2)
            width: sample.x - x - 10
            // The one in use is marked as in a menu.
            text: (row.name === list.font ? "* " : "  ") + row.name
            elide: Text.ElideRight
            color: row.ink
        }

        Label {
            id: sample
            x: row.width - 150
            y: list.pixels.snap((row.height - height) / 2)
            width: 130
            text: "Aa Gg 0123"
            elide: Text.ElideRight
            color: row.ink
            font.family: row.name
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {
                list.forceActiveFocus();
                list.currentIndex = row.index;
                list.chosen(row.name);
            }
        }
    }
}
