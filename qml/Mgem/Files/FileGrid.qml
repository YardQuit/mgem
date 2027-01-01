// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "Listing.js" as Listing

/*!
    Items of a folder as icons with their names, or as a list. Only those in view are drawn.
    One can be selected with a click, the arrows or the first letters of its name, and
    several with Ctrl, Shift or a frame drawn around them. FileSearch takes the letters
    for a box instead.
*/
GridView {
    id: grid

    /*! The items, as Listing.sorted returns them. One that is null leaves its place empty. */
    property var items: []
    /*! The pixels of the screen the view is on. */
    property PixelGrid pixels: PixelGrid {}
    /*! How items are shown: "icons", "list" or "details", a list with size and date. */
    property string fileView: "icons"
    /*! Whether names have paper behind them, for a view that has none itself. */
    property bool backed: false
    /*! The selected items, in their order. */
    readonly property var chosen: ready ? items.filter(item => item && marks[item.uri]) : []
    /*! Whether the items are those of the folder that is meant. Until then nothing can be done with them. */
    property bool ready: true
    /*! The selected item when it is the only one, or null. */
    readonly property var selected: chosen.length === 1 ? chosen[0] : null
    /*! The URIs of the selected items, as the names of an object. It changes only when the selection does. */
    property var marks: ({})

    /*! Whether Return opens several selected ones, by \l severalOpened. */
    property bool opensSeveral: false
    /*!
        How items are selected where that is all that is done with them: "one" alone, or "several", where Ctrl with an
        arrow goes on without selecting and Space selects the present item or takes it out.
    */
    property string choosing: ""
    /*! Whether one click opens an item. With Ctrl or Shift it still only selects. */
    property bool oneClick: false

    /*! The item was double-clicked, or clicked with \l oneClick, or Return was pressed. */
    signal opened(item: var)
    /*! Return was pressed with several selected, where \l opensSeveral says that this does something. */
    signal severalOpened(items: var)
    /*! The right button was pressed at \a x, \a y. The item there is then selected. */
    signal menuRequested(x: real, y: real)
    /*! The selected items are being dragged away. */
    signal carried
    /*! F2 was pressed on the item. */
    signal renameRequested(item: var)
    /*! Delete was pressed on the items. */
    signal trashRequested(items: var)
    /*! Ctrl+C was pressed on the items, or Ctrl+X, and then they are \a cut. */
    signal copyRequested(items: var, cut: bool)
    /*! Ctrl+V was pressed. */
    signal pasteRequested
    /*! Ctrl+Z was pressed. */
    signal undoRequested
    /*!
        Files, as URIs, or none that MGEM can use, were dropped on \a item, or beside the items when it is null. \a copy
        says that they are to stay where they are too, and is always so for those that another
        program gives: a page in a browser may offer something else than what is seen.
    */
    signal dropped(uris: var, item: var, copy: bool)

    /*! What is dragged away, of the URIs of the items, as the mime data of a drag. */
    property var carry: uris => {
        const list = uris.map(uri => uri + "\r\n").join("");
        // Qt sends the first through the desktop portal, and nothing arrives where that is amiss.
        return ({ "text/uri-list": list, [grid.ownType]: list });
    }
    /*! Whether the item can be dragged away. */
    property var movable: item => item.uri.startsWith("file:///")
    /*! Whether something can be dropped on the item. */
    property var takes: item => item.folder
    /*! What a list of files is called between MGEM's windows. */
    readonly property string ownType: "application/x-mgem-files"
    /*! Whether a letter goes to the first name that begins with what is typed. */
    property bool jumps: true
    /*! Gives the grid the keyboard, or whatever takes the keys for it and hands them to \l take. */
    property var takeKeyboard: () => grid.forceActiveFocus()
    /*! The item under what is being dragged, or -1. */
    property int target: -1

    readonly property bool inRows: fileView !== "icons"
    readonly property real iconSize: inRows ? 24 : Theme.iconSize
    /*! How wide a place in the icon view is at least, for the icon and a name of some length. */
    readonly property real placeWidth: 110 * Theme.smallFontSize / 13 + Theme.iconSize - 48
    /*! Where names begin in a list. */
    readonly property real nameLeft: pixels.snap(iconSize + 14)
    /*! Width of the sizes in a list, or 0 when they are not shown. A narrow window leaves them out last. */
    readonly property real sizeWidth: fileView === "details" && cellWidth - sizeNeed >= nameNeed ? sizeNeed : 0
    /*! Width of the dates in a list, or 0 when they are not shown. */
    readonly property real dateWidth: fileView === "details" && cellWidth - sizeNeed - dateNeed >= nameNeed ? dateNeed : 0
    readonly property real sizeNeed: textWidth("999,999 bytes") + 16
    readonly property real dateNeed: textWidth(Listing.dateText(1798498680)) + 24
    readonly property real nameNeed: nameLeft + textWidth("a name of 20 letters")

    readonly property int columns: inRows ? 1 : Math.max(1, Math.floor((width - 16) / placeWidth))
    property string typed: ""
    // The item, by its URI, from which Shift selects.
    property string anchor: ""
    // Whether the present item changes without being what is selected.
    property bool settling: false
    /*! How many items stand in a line, along the flow. */
    readonly property int perLine: Math.max(1, Math.floor(flow === GridView.FlowLeftToRight
        ? (width - leftMargin - rightMargin) / cellWidth : (height - topMargin - bottomMargin) / cellHeight))

    /*! Shows other items. What is selected stays so, unless the items of \a wanted, by their URIs, are to be. */
    function show(next: var, wanted: var) {
        const present = wanted.length > 0 ? wanted[0] : items[currentIndex]?.uri;
        const kept = wanted.length > 0 ? all(wanted) : marks;
        const there = next.filter(item => item && kept[item.uri]).map(item => item.uri);
        settling = true;
        items = next;
        currentIndex = present ? next.findIndex(item => item?.uri === present) : -1;
        settling = false;
        if (wanted.length > 0 || there.length !== Object.keys(marks).length)
            marks = all(there);
        if (wanted.length > 0)
            anchor = present;
        if (currentIndex >= 0)
            positionViewAtIndex(currentIndex, GridView.Contain);
    }

    /*! Selects the item with this URI and brings it into view. */
    function select(uri: string) {
        const index = items.findIndex(item => item?.uri === uri);
        if (index === currentIndex)
            mark(index);
        currentIndex = index;
    }

    function textWidth(text: string): real {
        // The font is named so that a binding is worked out again when it changes.
        return metrics.font ? Math.ceil(metrics.advanceWidth(text)) : 0;
    }

    /*! Selects all items. */
    function selectAll() {
        if (choosing === "one")
            return;
        marks = all(items.filter(item => item).map(item => item.uri));
    }

    function all(uris: var): var {
        const found = {};
        for (const uri of uris)
            found[uri] = true;
        return found;
    }

    // Selects one item, or none.
    function mark(index: int) {
        const uri = items[index]?.uri;
        marks = all(uri ? [uri] : []);
        anchor = uri ?? "";
    }

    // Selects from the item \a from, by its URI, to the present one.
    function stretch(from: string) {
        const start = items.findIndex(item => item?.uri === from), end = currentIndex;
        if (start < 0 || end < 0 || choosing === "one") {
            mark(end);
            return;
        }
        marks = all(items.slice(Math.min(start, end), Math.max(start, end) + 1).filter(item => item).map(item => item.uri));
        anchor = from;
    }

    // Goes to an item that was pressed. The view stays, so that a second click hits the same one.
    function press(index: int, modifiers: int) {
        const uri = items[index].uri, from = anchor;
        settling = true;
        currentIndex = index;
        settling = false;
        if (modifiers & Qt.ShiftModifier && from !== "")
            stretch(from);
        else if (modifiers & Qt.ControlModifier && choosing !== "one") {
            marks = Object.assign({ [uri]: true }, marks);
            anchor = uri;
        } else if (!marks[uri])
            mark(index);
    }

    // The items in a frame, by their URIs. The gaps between icons do not count.
    function within(frame: rect): var {
        const found = [], edge = inRows ? 0 : 14, across = flow === GridView.FlowLeftToRight;
        for (let index = 0; index < items.length; index++) {
            const line = Math.floor(index / perLine), place = index % perLine;
            const x = (across ? place : line) * cellWidth, y = (across ? line : place) * cellHeight;
            if (items[index] && x + edge < frame.x + frame.width && x + cellWidth - edge > frame.x
                    && y < frame.y + frame.height && y + cellHeight - edge > frame.y)
                found.push(items[index].uri);
        }
        return found;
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
        } while (currentIndex !== last && !items[currentIndex]);
        if (!items[currentIndex])
            currentIndex = start;
    }

    onCurrentIndexChanged: {
        if (settling)
            return;
        mark(currentIndex);
        if (currentIndex >= 0)
            positionViewAtIndex(currentIndex, GridView.Contain);
    }

    // The lines have another height now, so the place in the view means something else.
    onFileViewChanged: Qt.callLater(() => {
        forceLayout();
        if (currentIndex >= 0)
            positionViewAtIndex(currentIndex, GridView.Contain);
        else
            positionViewAtBeginning();
    })

    model: items.length
    currentIndex: -1
    leftMargin: 8
    topMargin: 14
    bottomMargin: 14
    // Beside a list there is room to begin a frame.
    cellWidth: pixels.snap((width - (inRows ? 32 : 16)) / columns - 0.5 / pixels.ratio)
    cellHeight: pixels.snap(inRows ? Math.max(iconSize, Theme.smallFontSize + 6) + 6 : Theme.smallFontSize + iconSize + 24)
    // Dragging with the mouse is for files, not for scrolling.
    acceptedButtons: Qt.NoButton
    boundsBehavior: Flickable.StopAtBounds
    highlightFollowsCurrentItem: false
    focus: true

    Accessible.role: Accessible.List

    // Selects the present item beside the others, or takes it out.
    function toggle() {
        const uri = items[currentIndex]?.uri;
        if (!uri)
            return;
        marks = all(marks[uri] ? Object.keys(marks).filter(one => one !== uri) : [...Object.keys(marks), uri]);
        anchor = uri;
    }

    // Goes where a key leads, without selecting anything.
    function wander(key: int): bool {
        const before = marks;
        settling = true;
        const went = travel(key);
        settling = false;
        marks = before;
        if (went && currentIndex >= 0)
            positionViewAtIndex(currentIndex, GridView.Contain);
        return went;
    }

    // Goes where a key leads. Returns whether it is one that does.
    function travel(key: int): bool {
        const arrow = [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].includes(key);
        const page = PageKeys.rows(height, cellHeight) * columns, last = count - 1;
        const goal = key === Qt.Key_Home || arrow && currentIndex < 0 ? 0 : key === Qt.Key_End ? last
            : key === Qt.Key_PageDown ? Math.min(last, Math.max(0, currentIndex) + page)
            : key === Qt.Key_PageUp ? Math.max(0, currentIndex - page) : -1;
        if (goal < 0 && !arrow)
            return false;
        const before = currentIndex;
        if (goal >= 0)
            currentIndex = goal;
        else
            step(key);
        // At the end several become one too.
        if (currentIndex === before)
            mark(before);
        return true;
    }

    /*! Goes a page further down, or up with \a by -1. Returns whether there is anything to go among. */
    function page(by: int): bool {
        return count > 0 && travel(by > 0 ? Qt.Key_PageDown : Qt.Key_PageUp);
    }

    Keys.onPressed: event => take(event)

    /*! Does what the key of \a event does here, and sets \c accepted if it did something. */
    function take(event: var) {
        const from = anchor, control = (event.modifiers & (Qt.ControlModifier | Qt.AltModifier)) === Qt.ControlModifier;
        event.accepted = true;
        if (control && event.key === Qt.Key_V)
            pasteRequested();
        else if (control && event.key === Qt.Key_Z)
            undoRequested();
        else if (count === 0)
            event.accepted = false;
        else if (control && event.key === Qt.Key_A)
            selectAll();
        else if (control && (event.key === Qt.Key_C || event.key === Qt.Key_X) && chosen.length > 0)
            copyRequested(chosen, event.key === Qt.Key_X);
        else if (choosing === "several" && control && wander(event.key))
            return;
        else if (choosing === "several" && event.key === Qt.Key_Space && !typed)
            toggle();
        else if (!(event.modifiers & Qt.AltModifier) && travel(event.key)) {
            if (event.modifiers & Qt.ShiftModifier)
                stretch(from);
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && selected)
            opened(selected);
        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && opensSeveral && chosen.length > 1)
            severalOpened(chosen);
        else if (event.key === Qt.Key_F2 && selected)
            renameRequested(selected);
        else if (event.key === Qt.Key_Delete && chosen.length > 0)
            trashRequested(chosen);
        else if (event.key === Qt.Key_Escape) {
            currentIndex = -1;
            mark(-1);
        } else if (jumps && (typed ? /^[^\x00-\x1f\x7f]/ : /^[^\s\x00-\x1f\x7f]/).test(event.text) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
            typed += event.text;
            pause.restart();
            find(typed);
        } else
            event.accepted = false;
    }

    FontMetrics {
        id: metrics
        font.family: Theme.fontFamily
        font.pixelSize: Theme.smallFontSize
    }

    Timer {
        id: pause
        interval: 1000
        onTriggered: grid.typed = ""
    }

    // Under the items: a click beside them selects nothing, and a frame is drawn from there.
    MouseArea {
        id: ground
        property point start
        property var before: ({})
        property bool framing: false
        // In the coordinates of the items, so that it stays with them when the view moves.
        property rect frame

        function draw() {
            if (grid.choosing === "one")
                return;
            const x = mouseX + grid.contentX, y = Math.max(0, Math.min(height, mouseY)) + grid.contentY;
            if (!framing && Math.abs(x - start.x) + Math.abs(y - start.y) < Qt.styleHints.startDragDistance)
                return;
            framing = true;
            frame = Qt.rect(Math.min(x, start.x), Math.min(y, start.y), Math.abs(x - start.x), Math.abs(y - start.y));
            const found = grid.within(frame), next = Object.assign({}, before, grid.all(found));
            if (Object.keys(next).join() !== Object.keys(grid.marks).join())
                grid.marks = next;
            if (found.length > 0) {
                grid.settling = true;
                grid.currentIndex = grid.items.findIndex(item => item?.uri === found[0]);
                grid.settling = false;
                grid.anchor = found[0];
            }
        }

        parent: grid
        anchors.fill: parent
        z: -1
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        preventStealing: true
        onPressed: mouse => {
            grid.takeKeyboard();
            const more = mouse.button === Qt.LeftButton && mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier);
            if (!more) {
                grid.currentIndex = -1;
                grid.mark(-1);
            }
            start = Qt.point(mouse.x + grid.contentX, mouse.y + grid.contentY);
            before = grid.marks;
            if (mouse.button === Qt.RightButton)
                grid.menuRequested(mouse.x, mouse.y);
        }
        onPositionChanged: if (pressedButtons & Qt.LeftButton) draw()
        onReleased: framing = false
        onCanceled: framing = false

        // Beyond the edge the view goes along.
        Timer {
            readonly property real beyond: ground.mouseY < 0 ? ground.mouseY : Math.max(0, ground.mouseY - ground.height)
            running: ground.framing && beyond !== 0 && grid.contentHeight > grid.height
            interval: 30
            repeat: true
            onTriggered: {
                const first = grid.originY - grid.topMargin, last = grid.originY + grid.contentHeight + grid.bottomMargin - grid.height;
                grid.contentY = Math.max(first, Math.min(last, grid.contentY + Math.max(-60, Math.min(60, beyond))));
                ground.draw();
            }
        }
    }

    Rectangle {
        objectName: "frame"
        parent: grid.contentItem
        visible: ground.framing
        z: 2
        x: ground.frame.x
        y: ground.frame.y
        width: ground.frame.width
        height: ground.frame.height
        color: "transparent"
        border.color: Theme.ink
        border.width: grid.pixels.snap(1)
    }

    // What is dragged goes through the compositor, so it can be dropped on other programs too.
    Item {
        id: load
        property var uris: []
        Drag.dragType: Drag.Automatic
        // The other side does not hear of keys, so Ctrl counts as the drag begins.
        property bool copy: false
        Drag.supportedActions: copy ? Qt.CopyAction : Qt.CopyAction | Qt.MoveAction
        Drag.proposedAction: copy ? Qt.CopyAction : Qt.MoveAction
        Drag.mimeData: grid.carry(uris)
        Drag.hotSpot: Qt.point(grid.iconSize / 2, grid.iconSize / 2)
        Drag.onDragFinished: uris = []
    }

    // Files came down at a place of the grid. Without \a movable they stay where they are too.
    function land(uris: var, x: real, y: real, movable: bool) {
        const under = items[indexAt(x + contentX, y + contentY)] ?? null;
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
        readonly property bool lit: !!grid.marks[item?.uri] || grid.target === index

        objectName: "cell" + index
        width: grid.cellWidth
        height: grid.cellHeight
        visible: item !== null
        z: lit ? 1 : 0

        Accessible.role: Accessible.ListItem
        Accessible.name: Listing.shown(item?.name ?? "")
        Accessible.selected: lit

        // In a list the whole line is filled, else the name alone.
        SelectionFill {
            width: cell.width
            height: Math.max(cell.height, name.y + name.height + 4)
            visible: cell.lit && grid.inRows
            radius: 6
            pixels: grid.pixels
        }

        // Where the keyboard is when that is not selected.
        Rectangle {
            objectName: "present"
            width: cell.width
            height: cell.height
            visible: grid.choosing === "several" && grid.activeFocus && cell.GridView.isCurrentItem && !cell.lit
            radius: 6
            color: "transparent"
            border.width: grid.pixels.line
            border.color: Theme.ink
        }

        Icon {
            id: icon
            x: grid.pixels.snap(grid.inRows ? 6 : (cell.width - width) / 2)
            y: grid.inRows ? grid.pixels.snap((cell.height - height) / 2) : 0
            size: grid.iconSize
            name: cell.item?.icon ?? "unknown"
            emblem: cell.item?.emblem ?? ""
            picture: cell.item?.picture ?? ""
            ratio: grid.pixels.ratio
            // On a filled line it is drawn in the line's two colours.
            readonly property bool filled: cell.lit && grid.inRows
            ink: filled ? Theme.accentInk : Theme.ink
            paper: filled ? Theme.accent : Theme.paper
        }

        Rectangle {
            x: name.x - 3
            y: name.y
            width: name.width + 6
            height: name.height
            visible: !grid.inRows && grid.backed && !cell.lit
            radius: 5
            color: Theme.paper
        }

        SelectionFill {
            x: name.x - 3
            y: name.y
            width: name.width + 6
            height: name.height
            visible: !grid.inRows && cell.lit
            radius: 5
            pixels: grid.pixels
        }

        Label {
            id: name
            objectName: "name"
            // In a list only a single one is shown whole, since each covers the lines below it.
            readonly property bool whole: cell.lit && (!grid.inRows || grid.selected === cell.item)
            x: grid.inRows ? grid.nameLeft : grid.pixels.snap((cell.width - width) / 2)
            y: grid.pixels.snap(grid.inRows ? (cell.height - height / lineCount) / 2 : grid.iconSize + 3)
            width: Math.min(implicitWidth, grid.inRows ? cell.width - x - grid.sizeWidth - grid.dateWidth - 6 : cell.width - 6)
            text: Listing.shown(cell.item?.name ?? "")
            horizontalAlignment: grid.inRows ? Text.AlignLeft : Text.AlignHCenter
            // Cut in the middle, the ending that tells the kind stays in view.
            // Selected, a long name is shown whole, over what is below it.
            elide: whole ? Text.ElideNone : Text.ElideMiddle
            wrapMode: whole ? Text.Wrap : Text.NoWrap
            font.pixelSize: Theme.smallFontSize
            color: cell.lit ? Theme.accentInk : Theme.ink
        }

        Loader {
            active: grid.sizeWidth > 0
            anchors.fill: parent

            sourceComponent: Item {
                Label {
                    objectName: "size"
                    x: cell.width - grid.dateWidth - width - 8
                    y: grid.pixels.snap((cell.height - height) / 2)
                    // What is in a folder is not counted, so it has no size to show.
                    text: !cell.item || cell.item.folder ? "" : Listing.sizeText(cell.item.size ?? 0)
                    font.pixelSize: Theme.smallFontSize
                    color: name.color
                }

                Label {
                    objectName: "date"
                    x: cell.width - width - 8
                    y: grid.pixels.snap((cell.height - height) / 2)
                    visible: grid.dateWidth > 0
                    text: Listing.dateText(cell.item?.modified ?? 0)
                    font.pixelSize: Theme.smallFontSize
                    color: name.color
                }
            }
        }

        MouseArea {
            id: area
            // Between the icons there is room to begin a frame.
            x: grid.inRows ? 0 : Math.min(icon.x, name.x) - 3
            width: cell.width - 2 * x
            height: grid.inRows ? cell.height : Math.min(cell.height, name.y + name.height)
            property bool dragged: false
            // Whether it was selected before it was pressed.
            property bool already: false
            // What was pressed, by its URI. When the folder changes, another item can come into this place.
            property string pressed
            readonly property bool same: grid.ready && cell.item?.uri === pressed
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            drag.target: pressedButtons & Qt.LeftButton && cell.item && grid.ready && grid.movable(cell.item) ? load : null
            drag.onActiveChanged: {
                if (drag.active) {
                    dragged = true;
                    load.uris = grid.chosen.filter(item => grid.movable(item)).map(item => item.uri);
                    load.Drag.imageSource = icon.source;
                    grid.carried();
                }
                load.Drag.active = drag.active;
            }
            onPressed: mouse => {
                grid.takeKeyboard();
                dragged = false;
                pressed = cell.item.uri;
                already = !!grid.marks[cell.item.uri];
                grid.press(cell.index, mouse.button === Qt.LeftButton ? mouse.modifiers : Qt.NoModifier);
                if (mouse.button === Qt.RightButton) {
                    const at = mapToItem(grid, mouse.x, mouse.y);
                    grid.menuRequested(at.x, at.y);
                }
            }
            onPositionChanged: mouse => { if (!drag.active) load.copy = (mouse.modifiers & Qt.ControlModifier) !== 0; }
            // Several can be dragged by one of them, so only a click without a drag changes them.
            onClicked: mouse => {
                if (mouse.button !== Qt.LeftButton || dragged || !same)
                    return;
                if (mouse.modifiers & Qt.ControlModifier) {
                    if (already)
                        grid.marks = grid.all(Object.keys(grid.marks).filter(uri => uri !== cell.item.uri));
                } else if (!(mouse.modifiers & Qt.ShiftModifier)) {
                    grid.mark(cell.index);
                    if (grid.oneClick)
                        grid.opened(cell.item);
                }
            }
            // The second click of someone who clicks twice out of habit opens nothing more.
            onDoubleClicked: mouse => {
                if (!grid.oneClick && same && mouse.button === Qt.LeftButton && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                    grid.opened(cell.item);
            }
        }
    }
}
