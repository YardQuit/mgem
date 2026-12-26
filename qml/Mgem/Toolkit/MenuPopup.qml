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

    /*! Space around the menu for its shadow. */
    readonly property int room: 30

    /*! Opens the menu with its corner at \a x, \a y in \a item. */
    function openAt(item: Item, x: real, y: real) {
        menu.hanging = false;
        show(item, x, y);
    }

    /*! Opens the menu hanging from the lower edge of \a item. */
    function openUnder(item: Item) {
        menu.hanging = true;
        show(item, 0, item.height);
    }

    function close() {
        visible = false;
    }

    function show(item: Item, x: real, y: real) {
        close();
        menu.current = -1;
        anchor.item = item;
        anchor.rect.x = Math.round(x) - room;
        anchor.rect.y = Math.round(y) - (menu.hanging ? 0 : room);
        visible = true;
        menu.forceActiveFocus();
    }

    anchor.edges: Edges.Top | Edges.Left
    anchor.gravity: Edges.Bottom | Edges.Right
    anchor.adjustment: PopupAdjustment.Slide
    grabFocus: true
    color: "transparent"
    implicitWidth: menu.width + 2 * room
    implicitHeight: menu.y + menu.height + room
    mask: Region { item: menu }

    // The compositor closes the menu for a click in another program, but passes on
    // one in the menu's own window.
    MouseArea {
        parent: popup.anchor.item?.Window.contentItem ?? null
        anchors.fill: parent
        z: 1000
        visible: popup.visible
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
        x: popup.room
        y: hanging ? 0 : popup.room
        width: implicitWidth
        height: implicitHeight
        pixels: PixelGrid { ratio: popup.devicePixelRatio }
        onCloseRequested: popup.close()
    }
}
