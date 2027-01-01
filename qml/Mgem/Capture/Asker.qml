// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A Guard over what is chosen on the screen, which says which program gets that and when one can choose. */
Guard {
    id: asker

    /*! What is asked for, and by whom. */
    required property string text
    property PixelGrid pixels: PixelGrid {}

    ScreenNote {
        objectName: "asks"
        x: pixels.snap((parent.width - width) / 2)
        y: pixels.snap(40)
        pixels: asker.pixels
        text: asker.text + "\n" + (asker.refused ? qsTr("Move the pointer first, or tap somewhere else, then choose.")
            : asker.hands.over ? qsTr("You can choose now.")
            : qsTr("Keep your hands off the keys and buttons for a second, then choose."))
    }
}
