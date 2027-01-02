// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import "ViKeys.js" as ViKeys

/*!
    A list of choices. An item is chosen with a click, or with the arrows and
    Return, or by the first letters of its text and Return. Escape closes. One
    that is given less height than it asks for can be scrolled.

    J and K do what Down and Up do, and H and L what Left and Right do. With Shift
    they are letters like the others. Right opens what is under an item, and Left
    leads back out of it; in a menu bar they otherwise go to the menu beside.

    The menu only says that it wants to be closed. MenuPopup shows one in a
    window of its own.
*/
Item {
    id: menu

    default property list<MenuItem> items
    /*! Hangs from a menu bar: no line and no round corners at the top. */
    property bool hanging: false
    property real minimumWidth: hanging ? 240 : 160
    /*! A text that would make the menu wider than this is cut short. */
    property real maximumWidth: Infinity
    /*! The pixels of the screen the menu is on. */
    property PixelGrid pixels: PixelGrid {}
    property string fontFamily: Theme.fontFamily
    property int fontSize: Theme.fontSize
    /*! Position of the highlighted item, or -1. */
    property int current: -1
    /*!
        For a menu of a bar that a key has opened: a letter is for the menus of the bar, by their names, until one has
        moved into this menu.
    */
    property bool namesFirst: false

    /*! Whether the pointer is in the menu or an item is highlighted, so that none may change its place. */
    readonly property bool touched: pointer.containsMouse || current >= 0
    /*! Whether the pointer is in the menu. */
    readonly property bool hovered: pointer.containsMouse

    /*! An item was chosen or Escape was pressed. */
    signal closeRequested
    /*! In a menu bar, the menu beside this one was asked for: -1 the one before, 1 the one after. */
    signal sideRequested(by: int)
    /*! While \l namesFirst, the menu whose name begins with \a letter was asked for. */
    signal nameRequested(letter: string)

    readonly property real edge: pixels.line
    readonly property real padding: pixels.snap(5)
    readonly property real signSize: pixels.snap(fontSize + 4)
    /*!
        Whether a picture stands after the mark of an item that is checked, and not in its place, for a menu whose
        items have both.
    */
    property bool marksBesideSigns: false
    readonly property real signAt: 9 + (marksBesideSigns ? textWidth("* ", metrics) : 0)
    readonly property real indent: items.some(item => item.sign) ? signAt + signSize + 8 : 9 + textWidth("* ", metrics)
    readonly property list<real> tops: {
        const found = [padding];
        for (const item of items)
            found.push(found[found.length - 1] + heightOf(item));
        return found;
    }

    implicitWidth: {
        let widest = 0;
        for (const item of items)
            if (!item.line && item.present)
                // Its text is bold while it is selected, and the menu is not to change its width then.
                widest = Math.max(widest, textWidth(item.text, bold)
                    + (item.keys || item.more ? textWidth("  " + (item.more ? ">" : item.keys), metrics) : 0));
        return pixels.snap(Math.min(maximumWidth, Math.max(minimumWidth,
            Math.ceil(widest + indent) + 9 + 2 * (padding + edge))));
    }
    implicitHeight: view.contentHeight + (hanging ? 1 : 2) * edge
    focus: true

    Accessible.role: Accessible.PopupMenu

    /*! Chooses the item at \a index, unless it is a line, a heading or cannot be chosen. */
    function choose(index: int) {
        if (!usable(index))
            return;
        const item = items[index];
        if (item.takes && !item.takes())
            return;
        if (!item.stays)
            closeRequested();
        item.triggered();
    }

    /*! Asks for the menu of the item at \a index, if it has one. */
    function askMore(index: int) {
        if (usable(index) && items[index].more) {
            namesFirst = false;
            items[index].moreRequested();
        }
    }

    function usable(index: int): bool {
        return index >= 0 && index < items.length && !items[index].line && !items[index].heading
            && items[index].enabled && items[index].present;
    }

    function textWidth(text: string, measure: FontMetrics): real {
        // The font is named so that a binding is worked out again when it changes.
        return measure.font ? measure.advanceWidth(text) : 0;
    }

    function heightOf(item: MenuItem): real {
        return !item.present ? 0 : pixels.snap(item.line ? 11 : fontSize + 12);
    }

    /*! Position of the item that can be chosen at the height \a y, or -1. */
    function indexAt(y: real): int {
        const index = tops.findIndex((top, i) => y >= top && y < tops[i + 1]);
        return usable(index) ? index : -1;
    }

    /*! Forgets the highlighted item and goes back to the top, for when the menu is opened. */
    function reset() {
        kept = "";
        shifted = false;
        // Lines that are still on their way are not ones that have moved.
        Qt.callLater(() => menu.shifted = false);
        current = -1;
        namesFirst = false;
        pointer.scrolledTo = -1;
        view.contentY = 0;
    }

    /*! Scrolls as little as shows the item at \a index and the one beyond it. */
    function show(index: int) {
        const least = tops[Math.min(index + 2, items.length)] + padding - view.height;
        const most = tops[Math.max(index - 1, 0)] - padding;
        view.contentY = pixels.snap(Math.max(0, Math.min(Math.max(view.contentY, least), most,
            view.contentHeight - view.height)));
        pointer.scrolledTo = view.contentY;
    }

    /*! Highlights the next item that \a wanted accepts, from \a start on and around. */
    function seek(start: int, by: int, wanted: var) {
        const count = items.length;
        for (let i = 0; i < count; i++) {
            const index = ((start + i * by) % count + count) % count;
            if (usable(index) && (!wanted || wanted(items[index]))) {
                current = index;
                show(index);
                return;
            }
        }
    }

    // The tag of the highlighted item, by which it is found again, and whether the items are changing under it.
    property string kept
    property bool moving: false
    readonly property string tags: JSON.stringify(items.map(item => item.tag))
    onCurrentChanged: if (!moving) kept = items[current]?.tag ?? ""
    // Another item is then in the place of the highlighted one.
    onItemsChanged: {
        moving = true;
        current = -1;
        moving = false;
        Qt.callLater(follow);
    }
    onTagsChanged: Qt.callLater(follow)

    // Whether the lines have changed or moved since the pointer last moved. What is then under it is not what was
    // aimed at, so a click on a line that is not the highlighted one only highlights it.
    property bool shifted: false
    readonly property string shape: JSON.stringify(items.map(item => [lineOf(item), heightOf(item)]))
    onShapeChanged: {
        shifted = true;
        if (pointer.pressed)
            pointer.disturbed = true;
    }

    // What line an item is. A LineMenu keeps its items and tells them anew what they say.
    function lineOf(item: MenuItem): string {
        return item ? item.tag || item.text : "";
    }

    // Highlights the item that had the highlight, wherever it is now.
    function follow() {
        if (kept === "")
            return;
        const found = items.findIndex(item => item.tag === kept && item.present);
        current = found;
        // One that is gone is not taken up again should another come by that name.
        if (found < 0)
            kept = "";
    }

    Keys.onPressed: event => {
        event.accepted = true;
        const letter = event.modifiers & (Qt.ControlModifier | Qt.AltModifier) ? "" : event.text.trim().toLowerCase();
        const key = ViKeys.arrow(event) || event.key;
        // Into the menu: from then on letters are for its items.
        if ([Qt.Key_Down, Qt.Key_Up, Qt.Key_Home, Qt.Key_End].includes(key))
            namesFirst = false;
        const back = items.findIndex(item => item.back && item.present);
        if (key === Qt.Key_Down)
            seek(current + 1, 1, null);
        else if (key === Qt.Key_Up)
            seek(current < 0 ? items.length - 1 : current - 1, -1, null);
        else if (key === Qt.Key_Home)
            seek(0, 1, null);
        else if (key === Qt.Key_End)
            seek(items.length - 1, -1, null);
        else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space)
            choose(current);
        else if (key === Qt.Key_Right && usable(current) && items[current].more)
            askMore(current);
        else if (key === Qt.Key_Left && back >= 0)
            choose(back);
        else if (key === Qt.Key_Left || key === Qt.Key_Right) {
            if (hanging)
                sideRequested(key === Qt.Key_Left ? -1 : 1);
        } else if (key === Qt.Key_Escape)
            closeRequested();
        else if (letter === "")
            event.accepted = false;
        else if (namesFirst)
            nameRequested(letter);
        else
            seek(current + 1, 1, item => item.text.toLowerCase().startsWith(letter));
    }

    FontMetrics {
        id: metrics
        font.family: menu.fontFamily
        font.pixelSize: menu.fontSize
    }

    FontMetrics {
        id: bold
        font.family: menu.fontFamily
        font.pixelSize: menu.fontSize
        font.bold: true
    }

    Rectangle {
        objectName: "outline"
        anchors.fill: parent
        // Hanging, the top line lies above the menu and is cut off. A dark bar has no light line that the
        // sides could meet, and there the menu keeps its own.
        anchors.topMargin: menu.hanging && !Theme.dark ? -menu.edge : 0
        topLeftRadius: menu.hanging ? 0 : Theme.corner
        topRightRadius: topLeftRadius
        bottomLeftRadius: Theme.corner
        bottomRightRadius: Theme.corner
        color: Theme.paper
        border.width: menu.edge
        border.color: Theme.ink
    }

    Flickable {
        id: view
        objectName: "view"
        anchors.fill: parent
        anchors.topMargin: menu.hanging ? 0 : menu.edge
        anchors.bottomMargin: menu.edge
        contentHeight: menu.tops[menu.items.length] + menu.padding
        interactive: contentHeight > height
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds
        pixelAligned: true

        MouseArea {
            id: pointer

            // Where the keys have scrolled to, or -1.
            property real scrolledTo: -1
            // Where the pointer was last seen, in what is shown of the menu.
            property point place

            // Of the press that is going on: where and on what line it began, whether it only highlights, and whether
            // lines have moved since.
            property point from
            property string pressedLine
            property bool aiming: false
            property bool disturbed: false

            // Whether one place is so far from another that the hand has meant it, and has not only shaken.
            function far(one: point, other: point): bool {
                const enough = Qt.styleHints.startDragDistance;
                return Math.abs(one.x - other.x) >= enough || Math.abs(one.y - other.y) >= enough;
            }

            // Whether the pointer lies still and only the keys have moved the items below it. After lines have moved
            // it counts as still until it is far from where it was then.
            function still(x: real, y: real): bool {
                const now = Qt.point(x, y - view.contentY);
                const unmoved = Math.abs(now.x - place.x) < 0.5 && Math.abs(now.y - place.y) < 0.5;
                if (menu.shifted && !far(now, place) || view.contentY === scrolledTo && unmoved)
                    return true;
                if (!unmoved)
                    menu.shifted = false;
                place = now;
                return false;
            }

            width: view.width
            height: view.contentHeight
            hoverEnabled: true
            // A press goes on to other items, and does not pull the menu along.
            preventStealing: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onEntered: still(mouseX, mouseY)
            // Who turns the wheel looks at what comes.
            onWheel: wheel => {
                menu.shifted = false;
                wheel.accepted = false;
            }
            onPositionChanged: mouse => {
                if (pressed && far(Qt.point(mouse.x, mouse.y), from))
                    aiming = false;
                if (!still(mouse.x, mouse.y))
                    menu.current = menu.indexAt(mouse.y);
            }
            onPressed: mouse => {
                menu.namesFirst = false;
                // A press can come from a place that the pointer was not seen to move to.
                still(mouse.x, mouse.y);
                const index = menu.indexAt(mouse.y);
                from = Qt.point(mouse.x, mouse.y);
                pressedLine = menu.lineOf(menu.items[index] ?? null);
                aiming = menu.shifted && index !== menu.current;
                disturbed = false;
                menu.shifted = false;
                menu.current = index;
            }
            onExited: menu.current = -1
            onReleased: mouse => {
                // With lines moved during the press, only the line that it began on can be meant.
                if (aiming || disturbed && menu.lineOf(menu.items[menu.indexAt(mouse.y)] ?? null) !== pressedLine)
                    return;
                if (containsMouse && mouse.button === Qt.RightButton)
                    menu.askMore(menu.indexAt(mouse.y));
                else if (containsMouse)
                    menu.choose(menu.indexAt(mouse.y));
            }
        }

        Repeater {
            model: menu.items.length

            Item {
                id: row
                required property int index
                readonly property MenuItem item: menu.items[index]
                visible: item.present
                readonly property bool lit: menu.current === index
                readonly property color ink: !item.enabled ? Theme.dim : lit ? Theme.accentInk : Theme.ink

                objectName: "row" + index
                x: menu.edge + menu.padding
                // Without a place for a moment when the menu has got fewer items.
                y: menu.tops[index] ?? 0
                width: menu.width - 2 * x
                height: menu.heightOf(item)

                Accessible.role: item.line ? Accessible.Separator : item.heading ? Accessible.Heading : Accessible.MenuItem
                Accessible.name: item.text
                Accessible.checked: item.checked
                Accessible.description: item.more ? qsTr("Has a menu of its own") : ""

                Rectangle {
                    x: 9
                    y: menu.pixels.snap(5)
                    width: parent.width - 18
                    height: menu.pixels.line
                    visible: row.item.line
                    color: Theme.ink
                    opacity: 0.25
                }

                SelectionFill {
                    anchors.fill: parent
                    visible: row.lit
                    radius: 5
                    pixels: menu.pixels
                }

                Label {
                    x: 9
                    y: menu.pixels.snap((parent.height - height) / 2)
                    visible: !row.item.line && row.item.checked
                    text: "*"
                    color: row.ink
                    font.family: menu.fontFamily
                    font.pixelSize: menu.fontSize
                }

                Loader {
                    x: menu.signAt
                    y: menu.pixels.snap((parent.height - menu.signSize) / 2)
                    sourceComponent: row.item.sign
                    onLoaded: {
                        item.size = Qt.binding(() => menu.signSize);
                        item.pixels = Qt.binding(() => menu.pixels);
                        item.ink = Qt.binding(() => row.ink);
                    }
                }

                Label {
                    x: row.item.heading ? 9 : menu.indent
                    y: menu.pixels.snap((parent.height - height) / 2)
                    width: Math.min(implicitWidth, parent.width - x - 9 - (keys.text ? keys.width + 9 : 0))
                    elide: row.item.keepsEnd ? Text.ElideMiddle : Text.ElideRight
                    clip: true // marks piled on a letter would reach into the other lines
                    visible: !row.item.line
                    text: row.item.text
                    font.bold: row.item.heading || row.lit && row.item.enabled
                    color: row.ink
                    font.family: menu.fontFamily
                    font.pixelSize: menu.fontSize
                }

                Label {
                    id: keys
                    objectName: "keys"
                    x: parent.width - width - 9
                    y: menu.pixels.snap((parent.height - height) / 2)
                    visible: !row.item.line
                    text: row.item.more ? ">" : row.item.keys
                    // The names are what is read first.
                    color: row.item.more || row.lit ? row.ink : Theme.dim
                    font.family: menu.fontFamily
                    font.pixelSize: menu.fontSize
                }
            }
        }
    }

    ScrollBar {
        anchors { top: view.top; bottom: view.bottom; right: view.right }
        flickable: view
        overlay: true
        pixels: menu.pixels
    }
}
