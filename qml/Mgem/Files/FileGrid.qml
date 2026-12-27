// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "Listing.js" as Listing

/*!
    Items of a folder as icons with their names. Only those in view are drawn.
    One can be selected with a click, the arrows or the first letters of its name.
*/
GridView {
    id: grid

    /*! The items, as Listing.sorted returns them. One that is null leaves its place empty. */
    property var items: []
    /*! The pixels of the screen the view is on. */
    property PixelGrid pixels: PixelGrid {}
    /*! Whether names have paper behind them, for a view that has none itself. */
    property bool backed: false
    /*! The selected item, or null. */
    readonly property var selected: items[currentIndex] ?? null

    /*! The item was double-clicked, or Return was pressed. */
    signal opened(item: var)
    /*! The right button was pressed at \a x, \a y. The item there is then selected. */
    signal menuRequested(x: real, y: real)
    /*! F2 was pressed on the item. */
    signal renameRequested(item: var)
    /*! Delete was pressed on the item. */
    signal trashRequested(item: var)
    /*!
        Files, as URIs, or none that MGEM can use, were dropped on \a item, or beside the items when it is null. \a copy
        says that they are to stay where they are too, and is always so for those that another
        program gives: a page in a browser may offer something else than what is seen.
    */
    signal dropped(uris: var, item: var, copy: bool)

    /*! Something was dropped on an item that \l refuses it. */
    signal dropRefused(item: var)

    /*! Whether the item can be dragged away. */
    property var movable: item => item.uri.startsWith("file:///")
    /*! Whether something can be dropped on the item. */
    property var takes: item => item.folder
    /*! Whether a drop on the item is an error and not one beside the items. */
    property var refuses: item => false
    /*! What a list of files is called between MGEM's windows. */
    readonly property string ownType: "application/x-mgem-files"
    /*! The item under what is being dragged, or -1. */
    property int target: -1

    readonly property int columns: Math.max(1, Math.floor((width - 16) / (110 * Theme.smallFontSize / 13)))
    property string typed: ""
    /*! Whether the selection comes from a click. The view then stays, so that a second click hits the same item. */
    property bool clicked: false

    /*! Selects the item with this URI and brings it into view. */
    function select(uri: string) {
        currentIndex = items.findIndex(item => item?.uri === uri);
    }

    /*! Selects the next item whose name starts with \a text. */
    function find(text: string) {
        const wanted = text.toLowerCase(), count = items.length;
        // While more letters are typed, the present item may still be the one.
        const start = currentIndex + (text.length > 1 ? 0 : 1);
        for (let i = 0; i < count; i++) {
            const index = (Math.max(0, start) + i) % count;
            if (items[index]?.name.toLowerCase().startsWith(wanted)) {
                currentIndex = index;
                return;
            }
        }
    }

    // Goes on in the direction of an arrow until there is an item.
    function step(key: int) {
        const start = currentIndex, move = { [Qt.Key_Left]: moveCurrentIndexLeft, [Qt.Key_Right]: moveCurrentIndexRight,
            [Qt.Key_Up]: moveCurrentIndexUp, [Qt.Key_Down]: moveCurrentIndexDown }[key];
        let last;
        do {
            last = currentIndex;
            move();
        } while (currentIndex !== last && !selected);
        if (!selected)
            currentIndex = start;
    }

    onCurrentIndexChanged: {
        if (!clicked && currentIndex >= 0)
            positionViewAtIndex(currentIndex, GridView.Contain);
    }

    model: items.length
    currentIndex: -1
    leftMargin: 8
    topMargin: 14
    bottomMargin: 14
    cellWidth: pixels.snap((width - 16) / columns - 0.5 / pixels.ratio)
    cellHeight: pixels.snap(Theme.smallFontSize + 72)
    // Dragging with the mouse is for files, not for scrolling.
    acceptedButtons: Qt.NoButton
    boundsBehavior: Flickable.StopAtBounds
    highlightFollowsCurrentItem: false
    focus: true

    Accessible.role: Accessible.List

    Keys.onPressed: event => {
        const page = Math.max(1, Math.floor(height / cellHeight)) * columns, last = count - 1;
        event.accepted = true;
        if (count === 0)
            event.accepted = false;
        else if (event.key === Qt.Key_Home)
            currentIndex = 0;
        else if (event.key === Qt.Key_End)
            currentIndex = last;
        else if (event.key === Qt.Key_PageDown)
            currentIndex = Math.min(last, Math.max(0, currentIndex) + page);
        else if (event.key === Qt.Key_PageUp)
            currentIndex = Math.max(0, currentIndex - page);
        else if (currentIndex < 0 && [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].includes(event.key))
            currentIndex = 0;
        else if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].includes(event.key))
            step(event.key);
        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && selected)
            opened(selected);
        else if (event.key === Qt.Key_F2 && selected)
            renameRequested(selected);
        else if (event.key === Qt.Key_Delete && selected)
            trashRequested(selected);
        else if (event.key === Qt.Key_Escape)
            currentIndex = -1;
        else if ((typed ? /^[^\x00-\x1f\x7f]/ : /^[^\s\x00-\x1f\x7f]/).test(event.text) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
            typed += event.text;
            pause.restart();
            find(typed);
        } else
            event.accepted = false;
    }

    Timer {
        id: pause
        interval: 1000
        onTriggered: grid.typed = ""
    }

    // Under the items: a click beside them selects nothing.
    MouseArea {
        parent: grid
        anchors.fill: parent
        z: -1
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: mouse => {
            grid.forceActiveFocus();
            grid.currentIndex = -1;
            if (mouse.button === Qt.RightButton)
                grid.menuRequested(mouse.x, mouse.y);
        }
    }

    // What is dragged goes through the compositor, so it can be dropped on other programs too.
    Item {
        id: load
        property var item: null
        Drag.dragType: Drag.Automatic
        // The other side does not hear of keys, so Ctrl counts as the drag begins.
        property bool copy: false
        Drag.supportedActions: copy ? Qt.CopyAction : Qt.CopyAction | Qt.MoveAction
        Drag.proposedAction: copy ? Qt.CopyAction : Qt.MoveAction
        readonly property string list: (item?.uri ?? "") + "\r\n"
        // Qt sends the first through the desktop portal, and nothing arrives where that is amiss.
        Drag.mimeData: ({ "text/uri-list": list, [grid.ownType]: list })
        Drag.hotSpot: Qt.point(24, 24)
        Drag.onDragFinished: item = null
    }

    // Files came down at a place of the grid. Without \a movable they stay where they are too.
    function land(uris: var, x: real, y: real, movable: bool) {
        const under = items[indexAt(x + contentX, y + contentY)] ?? null;
        if (under && refuses(under))
            dropRefused(under);
        else
            dropped(uris, under && takes(under) && !uris.some(uri => Listing.same(uri, under.uri)) ? under : null, !movable);
    }

    DropArea {
        parent: grid
        anchors.fill: parent

        function look(drag) {
            const uris = Listing.filesIn(drag.getDataAsString(drag.formats.includes(grid.ownType) ? grid.ownType : "text/uri-list"));
            const index = grid.indexAt(drag.x + grid.contentX, drag.y + grid.contentY), item = grid.items[index];
            grid.target = item && grid.takes(item) && !uris.some(uri => Listing.same(uri, item.uri)) ? index : -1;
            return uris;
        }

        keys: ["text/uri-list"]
        onEntered: drag => look(drag)
        onPositionChanged: drag => look(drag)
        onExited: grid.target = -1
        onDropped: drop => {
            const uris = look(drop);
            grid.target = -1;
            // Whoever gave the files is not to remove them: a move is made here.
            drop.accept(Qt.CopyAction);
            grid.land(uris, drop.x, drop.y, drop.formats.includes(grid.ownType) && (drop.supportedActions & Qt.MoveAction) !== 0);
        }
    }

    delegate: Item {
        id: cell
        required property int index
        readonly property var item: grid.items[index] ?? null
        readonly property bool lit: GridView.isCurrentItem || grid.target === index

        objectName: "cell" + index
        width: grid.cellWidth
        height: grid.cellHeight
        visible: item !== null
        z: lit ? 1 : 0

        Accessible.role: Accessible.ListItem
        Accessible.name: Listing.shown(item?.name ?? "")
        Accessible.selected: lit

        Rectangle {
            anchors.fill: icon
            visible: cell.lit
            radius: 6
            color: Theme.ink
        }

        Icon {
            id: icon
            x: grid.pixels.snap((cell.width - width) / 2)
            name: cell.item?.icon ?? "unknown"
            emblem: cell.item?.emblem ?? ""
            ratio: grid.pixels.ratio
            ink: cell.lit ? Theme.paper : Theme.ink
            paper: cell.lit ? Theme.ink : Theme.paper
        }

        Rectangle {
            x: name.x - 3
            y: name.y
            width: name.width + 6
            height: name.height
            visible: cell.lit || grid.backed
            radius: 5
            color: cell.lit ? Theme.ink : Theme.paper
        }

        Label {
            id: name
            objectName: "name"
            x: grid.pixels.snap((cell.width - width) / 2)
            y: grid.pixels.snap(51)
            width: Math.min(implicitWidth, cell.width - 6)
            text: Listing.shown(cell.item?.name ?? "")
            horizontalAlignment: Text.AlignHCenter
            // Cut in the middle, the ending that tells the kind stays in view.
            // Selected, a long name is shown whole, over what is below it.
            elide: cell.lit ? Text.ElideNone : Text.ElideMiddle
            wrapMode: cell.lit ? Text.Wrap : Text.NoWrap
            font.pixelSize: Theme.smallFontSize
            color: cell.lit ? Theme.paper : Theme.ink
        }

        MouseArea {
            id: area
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            drag.target: pressedButtons & Qt.LeftButton && cell.item && grid.movable(cell.item) ? load : null
            drag.onActiveChanged: {
                if (drag.active) {
                    load.item = cell.item;
                    load.Drag.imageSource = icon.source;
                }
                load.Drag.active = drag.active;
            }
            onPressed: mouse => {
                grid.forceActiveFocus();
                grid.clicked = true;
                grid.currentIndex = cell.index;
                grid.clicked = false;
                if (mouse.button === Qt.RightButton) {
                    const at = mapToItem(grid, mouse.x, mouse.y);
                    grid.menuRequested(at.x, at.y);
                }
            }
            onPositionChanged: mouse => { if (!drag.active) load.copy = (mouse.modifiers & Qt.ControlModifier) !== 0; }
            onDoubleClicked: mouse => {
                if (mouse.button === Qt.LeftButton)
                    grid.opened(cell.item);
            }
        }
    }
}
