// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import "PageKeys.js" as PageKeys
import "ViKeys.js" as ViKeys

/*!
    A long list to choose one from. Typing the beginning of a name goes to it.
*/
ListView {
    id: list

    /*!
        The choices, each with its \c name and \c value. One with a \c family shows a few
        letters of that font, one with a \c detail that text at the right, and one with an
        \c icon and perhaps a \c picture has that before it, as Icon takes them, or only the room for it when it is
        empty. A mark stands before the one in use, or before those that are \c marked where items say so. The names of
        those that are \c bold are in bold letters.
    */
    property var items: []
    /*! The side of the icons. */
    property real iconSize: 24
    /*! The value in use. */
    property string current
    /*! What the items were searched for with, if they were. */
    property string searched
    /*! Whether the first one is selected when there are items at last, and again each time \l searched changes. */
    property bool first: false
    /*! Whether one click only selects and two choose. The keyboard then stays where it is, such as in a box to search with. */
    property bool twice: false
    /*! The number of items above a line that parts the list, or 0 for no line. */
    property int parting: 0
    /*!
        Whether H, J, K and L do what Left, Down, Up and Right do, for a list in which one does not type to find among
        many. With Shift they begin a name as other letters do, and within one that was begun they are part of it.
    */
    property bool vi: false
    property PixelGrid pixels: PixelGrid {}
    /*! The height of one row, for a list that is to show whole ones. */
    readonly property real rowHeight: pixels.snap(Math.max(Theme.fontSize + 16, iconSize + 6))

    /*! Another \a value was asked for. */
    signal chosen(value: string)
    /*! Another one was selected, such as by an arrow. */
    signal moved(value: string)
    /*! H or L was pressed in a list that is \l vi, for what Left or Right does there: \a by is -1 or 1. */
    signal aside(by: int)

    property string typed: ""
    // The selected value stays selected when the items get another order.
    property var before: []
    property string kept
    // Whether the first one is to be selected next.
    property bool renewed: true
    onSearchedChanged: renewed = true

    onCurrentIndexChanged: {
        if (items !== before)
            return;
        kept = items[currentIndex]?.value ?? "";
        if (currentIndex >= 0)
            moved(kept);
    }
    // Later, since the view goes to another row by itself when the number of items changes.
    onItemsChanged: Qt.callLater(settle)

    function settle() {
        const value = kept, toFirst = first && renewed && items.length > 0;
        before = items;
        currentIndex = toFirst ? 0 : items.findIndex(item => item.value === value);
        if (toFirst)
            positionViewAtBeginning();
        // One that is gone may come back.
        kept = items[currentIndex]?.value ?? value;
        if (items.length > 0)
            renewed = false;
    }

    /*! Selects the value in use, brings it into view and takes the keyboard. */
    function showCurrent() {
        light();
        forceActiveFocus();
    }

    /*! The same without taking the keyboard, which can be in a box that is about it. */
    function light() {
        before = items;
        currentIndex = items.findIndex(item => item.value === current);
        // Not what was selected in a list that was here before. The line above may change nothing.
        kept = current;
        positionViewAtIndex(Math.max(0, currentIndex), ListView.Center);
    }

    /*! Takes the keyboard, with the first one selected when none is. */
    function enter() {
        settle();
        if (currentIndex < 0 && count > 0)
            currentIndex = 0;
        forceActiveFocus();
    }

    /*! Selects the one a page further down, or up with \a by -1. Returns whether there is another. */
    function page(by: int): bool {
        settle();
        const next = PageKeys.further(currentIndex, by * PageKeys.rows(height, rowHeight), count);
        if (next < 0 || next === currentIndex)
            return false;
        currentIndex = next;
        positionViewAtIndex(next, ListView.Contain);
        return true;
    }

    function choose() {
        // Return can come right after the letter that changed the items.
        if (items !== before)
            settle();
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
    snapMode: ListView.SnapToItem
    highlightMoveDuration: 0
    keyNavigationEnabled: true

    Accessible.role: Accessible.List

    Keys.onReturnPressed: choose()
    Keys.onPressed: event => {
        const arrow = vi && typed === "" ? ViKeys.arrow(event) : 0;
        if (arrow === Qt.Key_Up)
            decrementCurrentIndex();
        else if (arrow === Qt.Key_Down)
            incrementCurrentIndex();
        else if (arrow)
            aside(arrow === Qt.Key_Left ? -1 : 1);
        // A space chooses, but within a name it is a part of it.
        else if (event.key === Qt.Key_Space && typed === "")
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
        readonly property color ink: lit ? Theme.accentInk : Theme.ink

        objectName: "item" + index
        width: list.width
        height: list.rowHeight
        color: Theme.paper

        Accessible.role: Accessible.ListItem
        Accessible.name: Search.called(item)
        Accessible.selected: lit

        SelectionFill {
            anchors.fill: parent
            visible: row.lit
            pixels: list.pixels
        }

        Loader {
            active: !!row.item.icon
            x: 14
            y: list.pixels.snap((row.height - height) / 2)
            sourceComponent: Icon {
                size: list.iconSize
                name: row.item.icon
                picture: row.item.picture ?? ""
                ratio: list.pixels.ratio
                ink: row.ink
                paper: row.lit ? Theme.accent : Theme.paper
                marked: row.lit ? { ink: Theme.ink, paper: Theme.paper } : { ink: Theme.accentInk, paper: Theme.accent }
            }
        }

        Label {
            x: row.item.icon === undefined ? 18 : 8 + list.iconSize
            y: list.pixels.snap((row.height - height) / 2)
            width: (sample.visible ? sample.x : side.visible ? side.x : row.width) - x - 10
            // The one in use is marked as in a menu.
            text: ((row.item.marked ?? row.item.value === list.current) ? "* " : "  ") + row.item.name
            elide: Text.ElideRight
            font.bold: row.item.bold ?? false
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

        Label {
            id: side
            visible: text !== ""
            x: row.width - width - 18
            y: list.pixels.snap((row.height - height) / 2)
            width: Math.min(implicitWidth, row.width / 2)
            text: row.item.detail ?? ""
            elide: Text.ElideRight
            color: row.ink
        }

        Rectangle {
            visible: list.parting > 0 && row.index === list.parting
            width: parent.width
            height: list.pixels.line
            color: Theme.ink
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {
                list.currentIndex = row.index;
                if (list.twice)
                    return;
                list.forceActiveFocus();
                list.choose();
            }
            onDoubleClicked: if (list.twice) list.choose()
        }
    }
}
