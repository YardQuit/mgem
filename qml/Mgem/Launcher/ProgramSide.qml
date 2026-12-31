// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit

/*!
    The list beside the programs: all of them, the collections, and the categories that have one. What is chosen is
    said by a key: "" for all, "collection:" and its name, or "category:" and its id. The arrows choose, programs
    can be dropped on a collection, and a collection has a menu.
*/
FocusScope {
    id: side

    /*! The programs of each group, as ProgramGroups.groups has them. */
    required property var groups
    /*! The collections, as the settings have them. */
    required property var collections
    /*! The key of what is shown. */
    property string chosen
    property PixelGrid pixels: PixelGrid {}
    /*! The mime type of programs that are dragged, their ids a line each. */
    property string programType

    /*! The group with this key is to be shown. */
    signal picked(key: string)
    /*! A new collection is wanted, with the programs of these ids. */
    signal newWanted(ids: var)
    /*! The programs of these ids were dropped on a collection. */
    signal dropped(name: string, ids: var)
    /*! The menu of a collection was asked for, at \a x, \a y in \a item. */
    signal menuRequested(name: string, item: Item, x: real, y: real)
    /*! A collection is to be renamed, or deleted. */
    signal renameWanted(name: string)
    signal deleteWanted(name: string)
    /*! A collection is to go one place up, with \a by -1, or down, with 1. */
    signal shifted(name: string, by: int)
    /*! The keyboard is to go back to the programs. */
    signal done

    /*! The line the keys are at. It is what is chosen, or the one for a new collection. */
    property string cursor: chosen
    onChosenChanged: cursor = chosen
    onActiveFocusChanged: if (activeFocus) cursor = chosen

    readonly property var lines: {
        const found = [{ key: "", text: qsTr("All programs"), count: groups.all.length },
            { heading: qsTr("Collections") }];
        for (const one of collections)
            found.push({ key: "collection:" + one.name, text: Listing.shown(one.name), name: one.name,
                count: groups.collection.get(one.name)?.length ?? 0 });
        found.push({ key: "new", text: qsTr("New collection...") }, { heading: qsTr("Categories") });
        for (const id of ProgramGroups.categories)
            if (groups.category.get(id).length > 0)
                found.push({ key: "category:" + id, text: ProgramGroups.label(id), count: groups.category.get(id).length });
        return found;
    }

    function at(key: string): int {
        return lines.findIndex(line => line.key === key);
    }

    /*! Asks for the menu of the collection that the keys are at, if they are at one. */
    function askMenu() {
        const index = at(cursor), line = lines[index];
        const row = list.itemAtIndex(index);
        if (line?.name !== undefined && row)
            menuRequested(line.name, row, 16, row.height);
    }

    // Goes to a line and shows its group.
    function go(index: int) {
        const line = lines[index];
        if (line?.key === undefined)
            return;
        cursor = line.key;
        list.positionViewAtIndex(index, ListView.Contain);
        if (line.key !== "new")
            picked(line.key);
    }

    // Goes to the next line that can be chosen.
    function step(by: int) {
        let index = at(cursor) + by;
        while (lines[index] && lines[index].key === undefined)
            index += by;
        go(index);
    }

    function press(line: var) {
        if (line.key === "new")
            newWanted([]);
        else
            picked(line.key);
    }

    // With Ctrl the keys are about the collection that they are at.
    function control(key: int): bool {
        const name = lines[at(cursor)]?.name;
        if (name === undefined)
            return false;
        if (key === Qt.Key_Up || key === Qt.Key_Down)
            shifted(name, key === Qt.Key_Up ? -1 : 1);
        else if (key === Qt.Key_Delete)
            deleteWanted(name);
        else
            return false;
        return true;
    }

    Keys.onPressed: event => {
        const line = lines[at(cursor)];
        event.accepted = true;
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
            event.accepted = event.modifiers === Qt.ControlModifier && control(event.key);
        else if (event.key === Qt.Key_F2 && line?.name !== undefined)
            renameWanted(line.name);
        else if (event.key === Qt.Key_Up)
            step(-1);
        else if (event.key === Qt.Key_Down)
            step(1);
        else if (event.key === Qt.Key_Home)
            go(0);
        else if (event.key === Qt.Key_End)
            go(lines.length - 1);
        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
                && cursor === "new")
            newWanted([]);
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Right
                || event.key === Qt.Key_Escape)
            done();
        else
            event.accepted = false;
    }

    activeFocusOnTab: true
    clip: true

    ListView {
        id: list

        anchors { fill: parent; topMargin: 6; rightMargin: side.pixels.line }
        focus: true
        model: side.lines.length
        // Room for the bar, which lies over the lines of a list that is too long.
        readonly property real barRoom: contentHeight > height ? side.pixels.snap(10) : 0
        keyNavigationEnabled: false
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds

        Accessible.role: Accessible.List
        Accessible.name: qsTr("Groups of programs")

        delegate: Item {
            id: row
            required property int index
            readonly property var line: side.lines[index] ?? ({})
            readonly property bool heading: line.heading !== undefined
            readonly property bool lit: !heading && line.key === (side.activeFocus ? side.cursor : side.chosen)
            readonly property color ink: lit ? Theme.accentInk : Theme.ink

            objectName: "line" + index
            width: list.width
            height: side.pixels.snap(heading ? Theme.fontSize + 20 : 2 * Theme.fontSize)

            Accessible.role: heading ? Accessible.Heading : Accessible.ListItem
            Accessible.name: heading ? line.heading
                : line.count === undefined ? line.text : qsTr("%1, %2 programs").arg(line.text).arg(line.count)
            Accessible.selected: lit
            Accessible.onPressAction: if (!heading) side.press(line)

            Rectangle {
                x: 12
                y: side.pixels.snap(6)
                width: parent.width - 24
                height: side.pixels.line
                visible: row.heading
                color: Theme.ink
                opacity: 0.25
            }
            Label {
                x: 16
                y: side.pixels.snap(13)
                width: parent.width - 28
                visible: row.heading
                elide: Text.ElideRight
                text: row.line.heading ?? ""
                font.bold: true
                font.pixelSize: Theme.smallFontSize
            }

            SelectionFill {
                anchors.fill: parent
                visible: row.lit
                pixels: side.pixels
            }
            Label {
                objectName: "text"
                x: 16
                y: side.pixels.snap((parent.height - height) / 2)
                width: parent.width - x - (number.visible ? number.width + 22 : 12) - list.barRoom
                visible: !row.heading
                elide: Text.ElideRight
                text: row.line.text ?? ""
                color: row.ink
                font.underline: row.lit && side.activeFocus
            }
            Label {
                id: number
                objectName: "number"
                x: side.pixels.snap(parent.width - width - 12 - list.barRoom)
                y: side.pixels.snap((parent.height - height) / 2)
                visible: row.line.count !== undefined
                text: row.line.count ?? ""
                color: row.lit ? Theme.accentInk : Theme.dim
                font.pixelSize: Theme.smallFontSize
            }
            Rectangle {
                anchors.fill: parent
                visible: drop.target === row.index
                color: "transparent"
                border.width: side.pixels.line * 2
                border.color: Theme.ink
            }

            MouseArea {
                anchors.fill: parent
                enabled: !row.heading
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => {
                    if (mouse.button === Qt.LeftButton)
                        side.press(row.line);
                    else if (row.line.name !== undefined)
                        side.menuRequested(row.line.name, row, mouse.x, mouse.y);
                }
            }
        }
    }

    DropArea {
        id: drop

        // The line under what is dragged, when something can be dropped on it, or -1.
        property int target: -1

        function look(drag) {
            const index = list.indexAt(drag.x, drag.y - list.y + list.contentY), line = side.lines[index];
            target = line && (line.name !== undefined || line.key === "new") ? index : -1;
        }

        anchors.fill: parent
        keys: [side.programType]
        onEntered: drag => look(drag)
        onPositionChanged: drag => look(drag)
        onExited: target = -1
        onDropped: drag => {
            look(drag);
            const line = side.lines[target], ids = drag.getDataAsString(side.programType).split("\n");
            target = -1;
            if (!line)
                return;
            drag.accept(Qt.CopyAction);
            if (line.name !== undefined)
                side.dropped(line.name, ids);
            else
                side.newWanted(ids);
        }
    }

    ScrollBar {
        x: parent.width - width - 5
        y: 5
        height: parent.height - 10
        overlay: true
        flickable: list
        pixels: side.pixels
    }

    Rectangle {
        x: parent.width - width
        width: side.pixels.line
        height: parent.height
        color: Theme.ink
    }
}
