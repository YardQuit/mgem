// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "Order.js" as Order
import "Pages.js" as Pages

/*!
    All pages of a document, small, to move them, turn them and take them out. Several can be chosen with
    Ctrl, Shift or Ctrl+A, and are moved by dragging them. The document itself is not changed by that: what
    became of its pages is in \l order.
*/
Item {
    id: arranging

    /*! More buttons for the bar at the foot. */
    default property alias more: buttons.data
    /*! The sizes of the pages in the file in points, [width, height]. */
    property var sizes: []
    /*! Returns the picture of a page for an entry of \l wanted, as in PdfReader's drawn, or undefined. */
    required property var drawnFor
    property PixelGrid pixels: PixelGrid {}

    /*! The pages as they are now, as in Order.js. */
    property var order: []
    /*! The places of the chosen ones, sorted. */
    property var chosen: []
    /*! Whether something is different from the file. */
    readonly property bool changed: Order.changed(order, sizes.length)
    readonly property bool canUndo: past.length > 0
    readonly property bool canRedo: future.length > 0
    /*! The pages to draw, as in PdfReader. */
    readonly property var wanted: order.slice(firstShown, firstShown + manyShown)
        // The file can be another one already, with fewer pages.
        .filter(entry => sizes[entry.page]).map(entry => wantFor(entry.page))
    /*! Whether pages are being dragged. Escape gives that up. */
    readonly property alias dragging: hand.dragging
    /*! What scrolls. */
    readonly property alias view: grid

    /*! The page at a place was double-clicked, or Return was pressed. */
    signal opened(at: int)
    /*! The right button was pressed at \a x, \a y. The page there is then chosen. */
    signal menuRequested(x: real, y: real)
    /*! Something cannot be done. \a reason is a sentence. */
    signal refused(reason: string)
    /*! Something was done, so that what was said before is no longer true. */
    signal acted

    // The place that the arrows go on from, and the one that Shift chooses from.
    property int present: 0
    property int anchor: 0
    // { order, chosen, present } each, as it was before something was done, and before that was undone.
    property var past: []
    property var future: []

    // The longer side of a small page, the places in a row, and the places that are drawn.
    readonly property int side: 150
    readonly property int columns: Math.max(1, Math.floor((grid.width - 2 * grid.leftMargin) / (side + 18)))
    readonly property int firstShown: Math.max(0, Math.floor((grid.contentY - grid.originY) / grid.cellHeight))
        * columns
    readonly property int manyShown: (Math.ceil(grid.height / grid.cellHeight) + 1) * columns

    /*! Begins with the pages as they are in the file, and the one at \a at chosen. */
    function begin(at: int) {
        past = [];
        future = [];
        order = Order.start(sizes.length);
        grid.forceLayout();
        go(at, Qt.NoModifier);
        grid.forceActiveFocus();
    }

    /*! Turns the chosen pages to the right by so many degrees, a multiple of 90. */
    function turn(by: int) {
        if (chosen.length)
            become(Order.turned(order, chosen, by), chosen, present);
    }

    /*! Takes the chosen pages out. One has to stay. */
    function takeOut() {
        if (chosen.length === order.length) {
            refused(qsTr("One page has to stay."));
            return;
        }
        if (!chosen.length)
            return;
        const next = Order.without(order, chosen), at = Math.min(chosen[0], next.length - 1);
        become(next, [at], at);
    }

    /*! Moves the chosen pages before the one that is at \a to now, or to the end. */
    function move(to: int) {
        const next = Order.moved(order, chosen, Math.max(0, Math.min(order.length, to)));
        // Dropped where they were.
        if (chosen.length && next.order.some((entry, at) => entry !== order[at]))
            become(next.order, next.chosen, next.chosen[Math.max(0, chosen.indexOf(present))]);
    }

    /*! Undoes what was done last. */
    function undo() {
        if (!canUndo)
            return;
        future = future.concat(state());
        const last = past[past.length - 1];
        past = past.slice(0, -1);
        show(last);
    }

    /*! Does again what was undone last. */
    function redo() {
        if (!canRedo)
            return;
        past = past.concat(state());
        const next = future[future.length - 1];
        future = future.slice(0, -1);
        show(next);
    }

    /*! Chooses all pages. */
    function selectAll() {
        chosen = Order.range(0, order.length - 1);
    }

    // Returns all that undoing brings back.
    function state(): var {
        return { order: order, chosen: chosen, present: present };
    }

    // Goes on with another order, and remembers the one before.
    function become(next: var, choice: var, at: int) {
        past = past.concat(state());
        future = [];
        show({ order: next, chosen: choice, present: at });
    }

    // Shows a state. The view stays where it is as far as it can, although a grid begins anew with another number.
    function show(state: var) {
        const y = grid.contentY;
        order = state.order;
        chosen = state.chosen;
        present = anchor = state.present;
        grid.forceLayout();
        const last = grid.originY + grid.contentHeight + grid.bottomMargin - grid.height;
        grid.contentY = Math.max(grid.originY - grid.topMargin, Math.min(last, y));
        grid.positionViewAtIndex(present, GridView.Contain);
        acted();
    }

    // Goes to a place, and chooses it, or with Shift all up to it.
    function go(at: int, modifiers: int) {
        present = Math.max(0, Math.min(order.length - 1, at));
        if (modifiers & Qt.ShiftModifier) {
            chosen = Order.range(anchor, present);
        } else {
            anchor = present;
            chosen = [present];
        }
        grid.positionViewAtIndex(present, GridView.Contain);
    }

    // Returns what to ask the reader for to draw a page of the file.
    function wantFor(page: int): var {
        const [width, height] = Pages.pixels(sizes[page], scaleOf(page) * pixels.ratio, 4000000);
        return { page: page, width: width, height: height };
    }

    // Units of length to a point, for the longer side to fill its place.
    function scaleOf(page: int): real {
        return side / Math.max(sizes[page][0], sizes[page][1]);
    }

    GridView {
        id: grid

        width: parent.width
        height: parent.height - bar.height
        model: arranging.order.length
        currentIndex: -1
        leftMargin: 14
        topMargin: 10
        bottomMargin: 10
        cellWidth: arranging.pixels.snap((width - 2 * leftMargin) / arranging.columns - 0.5 / arranging.pixels.ratio)
        cellHeight: arranging.pixels.snap(arranging.side + Theme.smallFontSize + 34)
        clip: true
        focus: true
        boundsBehavior: Flickable.StopAtBounds
        // Dragging with the mouse is for pages, not for scrolling.
        acceptedButtons: Qt.NoButton

        Accessible.role: Accessible.List

        // A page further down or up, for the window's keys.
        function page(by: int): bool {
            if (count === 0)
                return false;
            arranging.go(arranging.present + by * PageKeys.rows(height, cellHeight) * arranging.columns, 0);
            return true;
        }

        Keys.onPressed: event => {
            const { key, modifiers } = event, row = arranging.columns, at = arranging.present;
            const by = { [Qt.Key_Left]: -1, [Qt.Key_H]: -1, [Qt.Key_Right]: 1, [Qt.Key_L]: 1, [Qt.Key_Up]: -row,
                [Qt.Key_K]: -row, [Qt.Key_Down]: row, [Qt.Key_J]: row }[key];
            const rows = PageKeys.rows(height, cellHeight) * row;
            const to = { [Qt.Key_Home]: 0, [Qt.Key_End]: count - 1, [Qt.Key_PageUp]: at - rows,
                [Qt.Key_PageDown]: at + rows }[key];
            event.accepted = true;
            if (hand.dragging && key === Qt.Key_Escape)
                hand.dragging = false;
            else if (modifiers & Qt.ControlModifier)
                event.accepted = false;
            else if (modifiers & Qt.AltModifier && by !== undefined && arranging.chosen.length)
                arranging.move((by < 0 ? arranging.chosen[0] : arranging.chosen[arranging.chosen.length - 1] + 1) + by);
            else if (modifiers & Qt.AltModifier)
                event.accepted = false;
            else if (by !== undefined)
                arranging.go(at + by < 0 || at + by >= count ? at : at + by, modifiers);
            else if (to !== undefined)
                arranging.go(to, modifiers);
            else if (key === Qt.Key_R)
                arranging.turn(modifiers & Qt.ShiftModifier ? -90 : 90);
            else if (key === Qt.Key_Delete)
                arranging.takeOut();
            else if (key === Qt.Key_Return || key === Qt.Key_Enter)
                arranging.opened(at);
            else
                event.accepted = false;
        }

        delegate: Item {
            id: cell
            required property int index
            // While pages go, one that is not there any more can still be asked about.
            readonly property var entry: arranging.order[index] ?? { page: 0, turn: 0 }
            readonly property var size: arranging.sizes[entry.page] ?? [1, 1]
            readonly property var drawn: arranging.sizes[entry.page] ? arranging.drawnFor(arranging.wantFor(entry.page))
                : undefined
            readonly property bool lit: arranging.chosen.includes(index)

            objectName: "page" + index
            width: grid.cellWidth
            height: grid.cellHeight

            Accessible.role: Accessible.ListItem
            Accessible.name: name.text
            Accessible.selected: lit

            Rectangle {
                x: arranging.pixels.snap((cell.width - width) / 2)
                y: 2
                width: arranging.side + 12
                height: width
                color: "transparent"
                border.width: cell.lit ? 2 : 0
                border.color: Theme.ink
            }

            PdfPage {
                readonly property real scaled: arranging.side / Math.max(cell.size[0], cell.size[1])
                x: arranging.pixels.snap((cell.width - width) / 2)
                y: arranging.pixels.snap(8 + (arranging.side - height) / 2)
                width: arranging.pixels.snap(cell.size[0] * scaled)
                height: arranging.pixels.snap(cell.size[1] * scaled)
                rotation: cell.entry.turn
                opacity: hand.dragging && cell.lit ? 0.35 : 1
                enlarged: scaled
                pixels: arranging.pixels
                picture: cell.drawn?.file ?? ""
                failed: cell.drawn?.file === ""
            }

            Label {
                id: name
                x: 6
                y: arranging.side + 18
                width: cell.width - 12
                horizontalAlignment: Text.AlignHCenter
                text: cell.entry.page === cell.index ? String(cell.index + 1)
                    : qsTr("%1 (was %2)").arg(cell.index + 1).arg(cell.entry.page + 1)
                elide: Text.ElideRight
                font.pixelSize: Theme.smallFontSize
            }
        }

        // Where the pages that are dragged would go.
        Rectangle {
            parent: grid.contentItem
            visible: hand.dragging
            z: 2
            x: arranging.pixels.snap(hand.column * grid.cellWidth - width / 2)
            y: hand.row * grid.cellHeight + 2
            width: 4
            height: arranging.side + 12
            color: Theme.ink
        }
    }

    MouseArea {
        id: hand

        property bool dragging: false
        property bool held: false
        property point start
        // The gap between pages under the pointer: before this column of this row.
        property int column: 0
        property int row: 0

        // Returns the place under the pointer, or -1.
        function under(): int {
            return grid.indexAt(mouseX + grid.contentX, mouseY + grid.contentY);
        }

        function aim() {
            const last = arranging.order.length - 1, columns = arranging.columns;
            const y = Math.max(0, Math.min(height, mouseY)) + grid.contentY - grid.originY;
            row = Math.max(0, Math.min(Math.floor(last / columns), Math.floor(y / grid.cellHeight)));
            const many = Math.min(columns, last + 1 - row * columns);
            column = Math.max(0, Math.min(many, Math.round((mouseX + grid.contentX) / grid.cellWidth)));
        }

        anchors.fill: grid
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        preventStealing: true

        onPressed: mouse => {
            // Another button gives up what is being dragged.
            if (dragging) {
                dragging = false;
                return;
            }
            grid.forceActiveFocus();
            arranging.acted();
            const at = under();
            held = false;
            if (at < 0) {
                if (!(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                    arranging.chosen = [];
            } else if (mouse.button === Qt.LeftButton && mouse.modifiers & Qt.ControlModifier) {
                arranging.chosen = Order.toggled(arranging.chosen, at);
                arranging.present = arranging.anchor = at;
            } else if (mouse.button === Qt.LeftButton && mouse.modifiers & Qt.ShiftModifier) {
                arranging.go(at, mouse.modifiers);
            } else {
                // One of several chosen ones takes the others along.
                if (!arranging.chosen.includes(at))
                    arranging.chosen = [at];
                arranging.present = arranging.anchor = at;
                held = mouse.button === Qt.LeftButton;
            }
            start = Qt.point(mouse.x, mouse.y);
            if (mouse.button === Qt.RightButton)
                arranging.menuRequested(mouse.x, mouse.y);
        }
        onPositionChanged: mouse => {
            const far = Math.abs(mouse.x - start.x) + Math.abs(mouse.y - start.y);
            if (held && !dragging && far >= Qt.styleHints.startDragDistance) {
                dragging = true;
                // Given up with Escape, it does not begin again.
                held = false;
            }
            if (dragging)
                aim();
        }
        onReleased: {
            if (dragging)
                arranging.move(row * arranging.columns + column);
            else if (held)
                arranging.chosen = [arranging.present];
            dragging = held = false;
        }
        onCanceled: dragging = held = false
        onDoubleClicked: mouse => {
            if (mouse.button === Qt.LeftButton && under() >= 0)
                arranging.opened(under());
        }

        // Beyond the edge the view goes along.
        Timer {
            readonly property real beyond: hand.mouseY < 20 ? hand.mouseY - 20
                : Math.max(0, hand.mouseY - hand.height + 20)
            running: hand.dragging && beyond !== 0 && grid.contentHeight > grid.height
            interval: 30
            repeat: true
            onTriggered: {
                const first = grid.originY - grid.topMargin;
                const last = grid.originY + grid.contentHeight + grid.bottomMargin - grid.height;
                const by = Math.max(-40, Math.min(40, beyond / 2));
                grid.contentY = Math.max(first, Math.min(last, grid.contentY + by));
                hand.aim();
            }
        }
    }

    Rectangle {
        id: bar
        y: parent.height - height
        width: parent.width
        height: arranging.pixels.snap(buttons.height + 20)
        color: Theme.paper

        Rectangle { width: parent.width; height: arranging.pixels.line; color: Theme.ink }

        Flow {
            id: buttons
            x: 10
            y: arranging.pixels.snap(10)
            width: parent.width - 20
            spacing: 10

            Button {
                objectName: "left"
                text: qsTr("Turn left")
                enabled: arranging.chosen.length > 0
                pixels: arranging.pixels
                onClicked: arranging.turn(-90)
            }
            Button {
                objectName: "right"
                text: qsTr("Turn right")
                enabled: arranging.chosen.length > 0
                pixels: arranging.pixels
                onClicked: arranging.turn(90)
            }
            Button {
                objectName: "out"
                text: qsTr("Take out")
                enabled: arranging.chosen.length > 0
                pixels: arranging.pixels
                onClicked: arranging.takeOut()
            }
        }
    }
}
