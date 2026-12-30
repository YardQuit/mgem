// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    What lies behind something that is selected, in a list, a menu or among files. What is on it, text and
    icons, is in Theme.accentInk. An accent that can hardly be told from the paper gets a line round it, so
    that the selected one is still told from the others.
*/
Rectangle {
    property PixelGrid pixels: PixelGrid {}

    color: Theme.accent
    border.width: Theme.accentFaint ? pixels.line : 0
    border.color: Theme.ink
}
