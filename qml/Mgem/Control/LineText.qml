// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A text in a SettingLine, in the middle of the line. A long one takes more lines. */
Label {
    required property Page page

    height: Math.max(page.lineHeight, implicitHeight)
    verticalAlignment: Text.AlignVCenter
    wrapMode: Text.Wrap
}
