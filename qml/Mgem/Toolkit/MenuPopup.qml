// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Effects
import Quickshell

/*!
    Shows a Menu above everything else, also beyond the edge of its window. A
    click elsewhere closes it, and so does choosing an item.
*/
PopupWindow {
    id: popup

    default property alias items: menu.items
    property alias fontFamily: menu.fontFamily
    property alias fontSize: menu.fontSize
    property alias maximumWidth: menu.maximumWidth
    property alias minimumWidth: menu.minimumWidth
    property alias namesFirst: menu.namesFirst
    property alias marksBesideSigns: menu.marksBesideSigns
    /*! Whether the menu takes the pointer and closes for a click elsewhere. A menu bar does so itself. */
    property bool grabs: true

    /*! Whether the pointer is in the menu or an item is highlighted, so that none may change its place. */
    readonly property alias touched: menu.touched
    /*! Whether the pointer is in the menu. */
    readonly property alias hovered: menu.hovered

    /*! What takes the keys, for a menu bar that passes them on. */
    readonly property Item keyTarget: menu

    /*! Space around the menu for its shadow. */
    readonly property int room: 30
    /*! The same at the left, where a menu may hang close to the edge of the screen. */
    property real leftRoom: room

    /*! What there is on the screen for the menu. A longer one is scrolled. */
    readonly property real most: (anchor.item?.QsWindow.window?.screen?.height ?? Infinity)
        - (menu.hanging ? under + 4 : 2 * room)
    /*! Where a hanging menu begins on the screen. */
    property real under: 0

    /*! The menu beside this one in a menu bar was asked for. */
    signal sideRequested(by: int)
    /*! While \l namesFirst, a menu of the bar was asked for by the letter its name begins with. */
    signal nameRequested(letter: string)

    /*! Opens the menu with its corner at \a x, \a y in \a item. */
    function openAt(item: Item, x: real, y: real) {
        menu.hanging = false;
        leftRoom = room;
        show(item, x, y);
    }

    /*! Opens the menu hanging from the lower edge of \a item. */
    function openUnder(item: Item) {
        menu.hanging = true;
        under = item.mapToItem(null, 0, item.height).y;
        leftRoom = Math.min(room, Math.round(item.mapToItem(null, 0, 0).x));
        show(item, 0, item.height);
    }

    function close() {
        visible = false;
    }

    /*! Highlights nothing and shows the menu from its beginning. */
    function reset() {
        menu.reset();
    }

    function show(item: Item, x: real, y: real) {
        close();
        reset();
        anchor.item = item;
        anchor.rect.x = Math.round(x) - leftRoom;
        anchor.rect.y = Math.round(y) - (menu.hanging ? 0 : room);
        visible = true;
        menu.forceActiveFocus();
    }

    anchor.edges: Edges.Top | Edges.Left
    anchor.gravity: Edges.Bottom | Edges.Right
    anchor.adjustment: menu.hanging ? PopupAdjustment.SlideX : PopupAdjustment.Slide
    grabFocus: grabs
    color: "transparent"
    implicitWidth: leftRoom + menu.width + room
    implicitHeight: menu.y + menu.height + room
    mask: Region { item: menu }

    // The compositor closes the menu for a click in another program, but passes on
    // one in the menu's own window.
    MouseArea {
        parent: popup.anchor.item?.Window.contentItem ?? null
        anchors.fill: parent
        z: 1000
        visible: popup.visible && popup.grabs
        acceptedButtons: Qt.AllButtons
        onPressed: popup.close()
    }

    RectangularShadow {
        anchors.fill: menu
        radius: Theme.corner
        offset.y: 8
        blur: 20
        color: Qt.rgba(0, 0, 0, Theme.shadow)
    }

    Menu {
        id: menu
        x: popup.leftRoom
        y: hanging ? 0 : popup.room
        width: implicitWidth
        height: Math.min(implicitHeight, pixels.snap(popup.most))
        pixels: PixelGrid { ratio: popup.devicePixelRatio }
        onCloseRequested: popup.close()
        onSideRequested: by => popup.sideRequested(by)
        onNameRequested: letter => popup.nameRequested(letter)
    }
}
