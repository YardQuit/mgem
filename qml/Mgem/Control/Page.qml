// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*! A page of the Control Panel: a column of settings under its name. It says what was asked for and shows \l values. */
Column {
    id: page

    /*! What the page is called, which stands above it. */
    property string title
    /*! Whether the name stands there. Where the section is called the same, it does not. */
    property bool named: true
    /*! Other words to find it by. */
    property string words
    /*! Whether the name is shown as selected, for a moment, as what was searched for. */
    property bool lit: false
    /*!
        What a search finds on the page besides its lines: each with a \c name, other \c words, the \c item to go to,
        and \c prepare, a function that shows it there.
    */
    property var spots: []
    /*! Whether there is anything on the page for this computer. */
    property bool offered: true
    /*! The settings, as Look.settings returns them. */
    property var values: Look.settings("{}").values
    property PixelGrid pixels: PixelGrid {}
    readonly property real labelWidth: pixels.snap(Theme.fontSize * 10)
    /*! The height of one line of what is put in a SettingLine. */
    readonly property real lineHeight: pixels.snap(Theme.fontSize + 14)

    /*! Some settings, by name, were asked for. */
    signal changed(changes: var)
    /*! A colour of one's own is to be chosen for a \a setting. */
    signal colourRequested(setting: string)

    spacing: 12

    Label {
        id: name
        visible: page.named
        text: page.title
        color: page.lit ? Theme.accentInk : Theme.ink
        Lit { z: -1; on: page.lit; label: name; x: -4; y: -2 }
        font.bold: true
        Accessible.role: Accessible.Heading
    }
}
