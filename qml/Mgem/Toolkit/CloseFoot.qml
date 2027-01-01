// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    The foot of a small window that has no row of buttons: a line, and "Close" where ButtonRow has it. It stands at the
    bottom of its parent, and what is above it ends at its top.
*/
Item {
    id: foot

    /*! Closes the window, as Ctrl+W does there. */
    required property var closing
    property PixelGrid pixels: PixelGrid {}

    y: pixels.snap(parent.height - height)
    width: parent.width
    height: pixels.snap(buttons.line + 32)

    Rectangle { width: parent.width; height: foot.pixels.line; color: Theme.ink }

    ButtonRow {
        id: buttons
        closing: foot.closing
        pixels: foot.pixels
    }
}
