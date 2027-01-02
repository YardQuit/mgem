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
    /*!
        Says which choice it is, where the choices of an open menu come and go: the highlight then stays on this one.
    */
    property string tag
    /*! A line between choices. The other properties are then not used. */
    property bool line: false
    /*! Only the text, as a name for the choices below it. It cannot be chosen. */
    property bool heading: false

    /*! Whether the menu stays open when it is chosen, because it only shows something else in the menu. */
    property bool stays: false
    /*! Whether there is a menu for it, which a mark at the right tells. */
    property bool more: false
    /*! Whether it leads back out of what was under an item. The Left key then chooses it. */
    property bool back: false
    /*! A picture before the text, or null. It is given its \c size, the \c pixels and the \c ink. */
    property Component sign: null
    /*! Whether a text too long for the menu is cut in its middle: its end tells it from another. */
    property bool keepsEnd: false
    /*! Says whether a choice is taken now, or null for always. The menu stays as it is where it is not. */
    property var takes: null

    /*! The item was chosen. The menu has asked to be closed before this, unless the item \l stays. */
    signal triggered
    /*! Its own menu was asked for, with the right button, the Right key or L. */
    signal moreRequested
}
