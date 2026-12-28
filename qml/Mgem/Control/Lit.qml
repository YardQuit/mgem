// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! What lies behind the name of a setting that was searched for. */
Rectangle {
    /*! The name. */
    required property Label label
    property bool on: false

    visible: on
    width: Math.min(label.implicitWidth, label.width) + 8
    height: label.height + 4
    color: Theme.ink
}
