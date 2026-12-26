// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

/*!
    The colours, font and corner that everything in MGEM is drawn with. The
    values here are the default theme.
*/
QtObject {
    /*! Background of windows, menus and dialogs. */
    property color paper: "#ffffff"
    /*! Lines, text and marks. Changes places with paper for a highlight. */
    property color ink: "#000000"
    /*! The one colour a theme adds. */
    property color accent: "#4fc36b"
    /*! Text on the accent. */
    property color accentInk: "#000000"
    /*! Text of less weight, such as the title of a window without focus. */
    property color dim: "#767676"

    /*! Font of menus, titles and text. */
    property string fontFamily: "Cascadia Mono NF"
    /*! Size of menus, titles and text. */
    property int fontSize: 14
    /*! Size of text beside the main text, such as the info line. */
    property int smallFontSize: 13

    /*! Radius of a window's corners. */
    property real corner: 9
    /*! Sheets of paper in a document's icon: 1, 2 or 3. */
    property int iconSheets: 2
}
