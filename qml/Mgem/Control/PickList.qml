// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*!
    A long list to choose one from. Typing the beginning of a name goes to it.
*/
ListView {
    id: list

    /*!
        The choices, each with its \c name and \c value. One with a \c family shows a few
        letters of that font.
    */
    property var items: []
    /*! The value in use. */
    property string current
    property PixelGrid pixels: PixelGrid {}

    /*! Another \a value was asked for. */
    signal chosen(value: string)

    property string typed: ""

    /*! Selects the value in use and brings it into view. */
    function showCurrent() {
        currentIndex = items.findIndex(item => item.value === current);
        positionViewAtIndex(Math.max(0, currentIndex), ListView.Center);
        forceActiveFocus();
    }

    function choose() {
        if (currentIndex >= 0)
            chosen(items[currentIndex].value);
    }

    function find(text: string) {
        typed += text.toLowerCase();
        pause.restart();
        const found = items.findIndex(item => item.name.toLowerCase().startsWith(typed));
        if (found >= 0)
            currentIndex = found;
    }

    model: items.length
    currentIndex: -1
    // The bars of the window scroll; dragging does not.
    acceptedButtons: Qt.NoButton
    boundsBehavior: Flickable.StopAtBounds
    highlightMoveDuration: 0
    keyNavigationEnabled: true

    Accessible.role: Accessible.List

    Keys.onReturnPressed: choose()
    Keys.onPressed: event => {
        // A space chooses, but within a name it is a part of it.
        if (event.key === Qt.Key_Space && typed === "")
            choose();
        else if (/^[^\x00-\x1f\x7f]$/.test(event.text) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier)))
            find(event.text);
        else
            return;
        event.accepted = true;
    }

    // After a pause a new name begins.
    Timer { id: pause; interval: 1000; onTriggered: list.typed = "" }

    delegate: Rectangle {
        id: row
        required property int index
        readonly property var item: list.items[index] ?? { name: "", value: "" }
        readonly property bool lit: ListView.isCurrentItem
        readonly property color ink: lit ? Theme.paper : Theme.ink

        objectName: "item" + index
        width: list.width
        height: list.pixels.snap(Theme.fontSize + 16)
        color: lit ? Theme.ink : Theme.paper

        Accessible.role: Accessible.ListItem
        Accessible.name: item.name
        Accessible.selected: lit

        Label {
            x: 18
            y: list.pixels.snap((row.height - height) / 2)
            width: (sample.visible ? sample.x : row.width) - x - 10
            // The one in use is marked as in a menu.
            text: (row.item.value === list.current ? "* " : "  ") + row.item.name
            elide: Text.ElideRight
            color: row.ink
        }

        Label {
            id: sample
            visible: row.item.family !== undefined
            x: row.width - 150
            y: list.pixels.snap((row.height - height) / 2)
            width: 130
            text: "Aa Gg 0123"
            elide: Text.ElideRight
            color: row.ink
            font.family: row.item.family ?? Theme.fontFamily
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {
                list.forceActiveFocus();
                list.currentIndex = row.index;
                list.choose();
            }
        }
    }
}
