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

    /*! Whether the menu stays open when it is chosen, because it only shows something else in the menu. */
    property bool stays: false
    /*! Whether there is a menu for it, which a mark at the right tells. */
    property bool more: false
    /*! A picture before the text, or null. It is given its \c size, the \c pixels and the \c ink. */
    property Component sign: null

    /*! The item was chosen. The menu has asked to be closed before this, unless the item \l stays. */
    signal triggered
    /*! Its own menu was asked for, with the right button or the Right key. */
    signal moreRequested
}
