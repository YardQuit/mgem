// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    Something to press or to choose, with a line in the accent colour under it, a gap between them, that says which one
    is meant: the one under the pointer, or the one with the keyboard once a key has moved it, as LastUsed has it. A
    window never has two. It is the root of such a thing, which says by activeFocusOnTab that Tab goes to it. The line
    lies outside the item, up to 8 below it, which what is around it has to leave room for.
*/
Item {
    id: item

    /*! The pixels of the screen it is on. */
    property PixelGrid pixels: PixelGrid {}
    /*! Whether the line is shown at all, for a thing that marks the keyboard in another way. */
    property bool lined: true
    /*! How far something round the item, such as a ring, reaches below it. The line lies below that. */
    property real clearance: 0

    // Heard before Tab goes on, and left for others to act on.
    Keys.onPressed: event => {
        const moves = [Qt.Key_Tab, Qt.Key_Backtab, Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down, Qt.Key_Home,
            Qt.Key_End, Qt.Key_PageUp, Qt.Key_PageDown];
        if (moves.includes(event.key) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
            LastUsed.keys(own.content);
    }

    // Kept off the item itself: a property there hides an id of the same name from a component made from it.
    QtObject {
        id: own
        // A window that is taken apart has none.
        readonly property Item content: item.Window.contentItem ?? null
        readonly property bool byKeys: content !== null && LastUsed.keyboard === content
        readonly property bool open: item.Window.visibility !== Window.Hidden

        onContentChanged: LastUsed.watch(content)
        // A window that is opened again is as new.
        onOpenChanged: if (!open) LastUsed.pointer(content)
    }

    HoverHandler { id: over }

    Rectangle {
        objectName: "underline"
        x: item.pixels.snap(6)
        y: item.pixels.snap(item.height + item.clearance + item.pixels.snap(3))
        width: item.pixels.snap(item.width - 12)
        height: item.pixels.snap(2)
        radius: 1
        visible: item.lined && item.enabled && (own.byKeys ? item.activeFocus : over.hovered)
        // An accent that can hardly be told from the paper would not be seen as so thin a line.
        color: Theme.accentFaint ? Theme.ink : Theme.accent
    }
}
