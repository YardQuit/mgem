// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import "PageKeys.js" as PageKeys
import "Places.js" as Places

/*!
    A window with MGEM's frame. It moves, changes size and fills the screen by
    itself. What its close box does is left to the program: a file window goes
    up a folder first.

    Page Down and Page Up go a page in what has the keyboard or in \l paged, as
    PageKeys has it.
*/
FloatingWindow {
    id: win

    /*! What is shown inside the frame. */
    default property alias contents: frame.contents
    /*! How much of the frame is shown, a value of Frame.Form. */
    property alias form: frame.form
    /*! A mark before the title, see Frame. */
    property alias tag: frame.tag
    /*! Text of the line under the title. */
    property alias info: frame.info
    /*! What the scroll bars scroll. */
    property alias flickable: frame.flickable
    /*! Whether an accessory can be made larger with a sizer. */
    property alias resizable: frame.resizable
    /*! Whether the frame draws the window's outer line. */
    property alias outlined: frame.outlined
    /*! Radius of the corners. */
    property alias corner: frame.corner
    /*! What a page down or up moves where nothing around the keyboard can be moved. */
    property Item paged: flickable
    /*! The pixels of the screen the window is on. */
    readonly property alias pixels: frame.pixels
    /*! How large a window can be and still be seen whole, with its frame, on the screen under the menu bar. */
    readonly property size room: Qt.size((screen?.width ?? 1280) - 20,
        (screen?.height ?? 720) - 2 * Theme.fontSize - 20)

    /*! The close box was clicked, with Shift when the window is to go \a entirely and not only back. */
    signal closeRequested(entirely: bool)

    color: "transparent"
    minimumSize: Qt.size(200, 150)

    function turnPage(by: int) {
        PageKeys.turn(frame.Window.activeFocusItem, frame, paged, by, frame.pixels.snap(Theme.fontSize + 16))
    }

    // Keys reach the frame only from what is in it, so these are for when nothing there has the keyboard.
    readonly property bool idle: !Places.within(frame.Window.activeFocusItem, frame)
    Shortcut { sequence: "PgDown"; enabled: win.idle; onActivated: win.turnPage(1) }
    Shortcut { sequence: "PgUp"; enabled: win.idle; onActivated: win.turnPage(-1) }

    ActiveLook {
        id: look
        hasKeyboard: frame.Window.active
    }

    Frame {
        id: frame
        anchors.fill: parent
        // A window that is closed still gets the keys when no other takes the keyboard. A Shortcut hears them all the
        // same, so one that does more than close the window has to ask whether it is visible.
        enabled: win.visible
        title: win.title
        // What the focused item and those around it leave.
        Keys.onPressed: event => {
            const by = PageKeys.way(event.key, event.modifiers);
            event.accepted = by !== 0;
            if (by)
                win.turnPage(by);
        }
        focused: look.active
        // The screen's own devicePixelRatio is rounded up at 1.25 and 1.5.
        ratio: win.devicePixelRatio
        onCloseRequested: entirely => win.closeRequested(entirely)
        onFullRequested: win.maximized = !win.maximized
        onMoveRequested: win.startSystemMove()
        onResizeRequested: win.startSystemResize(Qt.RightEdge | Qt.BottomEdge)
    }
}
