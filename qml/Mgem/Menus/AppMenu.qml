// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A menu of a program, such as File, for whatever shows it: the bar at the top or the program itself. */
QtObject {
    /*! Its name in the bar. */
    property string title
    /*! What it is for: "view" for the one that the bar puts the workspace under, otherwise empty. */
    property string role
    default property list<MenuItem> items
}
