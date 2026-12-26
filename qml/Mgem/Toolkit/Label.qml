// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    Text in the theme's font and ink. It is shown as it is, never read as markup,
    so a file name can hold anything.
*/
Text {
    textFormat: Text.PlainText
    color: Theme.ink
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize
}
