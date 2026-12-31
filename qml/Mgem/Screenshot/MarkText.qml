// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A line of text on a picture, and what one is typed in, so that both look the same. */
TextInput {
    required property real size
    readOnly: true
    activeFocusOnPress: !readOnly
    font.family: Theme.fontFamily
    font.pixelSize: Math.max(1, size)
    font.bold: true
    renderType: Text.QtRendering
}
