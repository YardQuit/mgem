// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! One choice in a Menu, a line between choices or a heading above some. */
QtObject {
    property string text
    /*! The keys that do the same, shown at the right. */
    property string keys
    /*! Shown with a mark in front, for a setting that is on. */
    property bool checked: false
    /*! Whether it can be chosen. */
    property bool enabled: true
    /*! Whether it is in the menu at all. */
    property bool present: true
    /*! A line between choices. The other properties are then not used. */
    property bool line: false
    /*! Only the text, as a name for the choices below it. It cannot be chosen. */
    property bool heading: false

    /*! The item was chosen. The menu has asked to be closed before this. */
    signal triggered
}
