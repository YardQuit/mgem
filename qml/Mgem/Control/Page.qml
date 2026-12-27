// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*! A page of the Control Panel: a column of settings. It says what was asked for and shows \l values. */
Column {
    /*! What the page is called in the list. */
    property string title
    /*! Whether the page is in the list. */
    property bool offered: true
    /*! The settings, as Look.settings returns them. */
    property var values: Look.settings("{}").values
    property PixelGrid pixels: PixelGrid {}
    readonly property real labelWidth: pixels.snap(Theme.fontSize * 10)

    /*! Some settings, by name, were asked for. */
    signal changed(changes: var)
    /*! A colour of one's own is to be chosen for a \a setting. */
    signal colourRequested(setting: string)

    spacing: 12
}
