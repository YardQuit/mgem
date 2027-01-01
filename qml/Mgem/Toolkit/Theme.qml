// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick
import "Palette.js" as Palette

/*!
    The colours, font and corner that everything in MGEM is drawn with. The
    values here are the usual ones; Settings puts a person's own in their place.
*/
QtObject {
    id: theme

    /*! Background of windows, menus and dialogs. */
    property color paper: "#fafafa"
    /*! Lines, text and marks. Changes places with paper in what is on or held down. */
    property color ink: "#000000"
    /*! Whether the paper is dark, as it is in dark mode. */
    readonly property bool dark: paper.hslLightness < 0.5
    /*! The one colour a theme adds. It fills what is selected, see SelectionFill. */
    property color accent: "#35a152"
    /*! Text on the accent. */
    property color accentInk: "#000000"
    /*! Whether the accent can hardly be told from the paper, so that what it fills needs a line. */
    property bool accentFaint: false
    /*! Text of less weight, such as the title of a window without focus. */
    property color dim: "#737373"
    /*! Colour of the active window's frame where there are no title bars, and of coloured lines in its title. */
    property color frame: "#ff5a1f"
    /*! Text that says why something could not be done: the red of the theme's palette. */
    property color error: "#c5210f"
    /*! Text that says what will not work as one might expect: its orange. */
    property color warning: "#a85f00"

    /*! Font of menus, titles and text. */
    property string fontFamily: "Cascadia Mono NF"
    /*! Size of menus, titles and text. */
    property int fontSize: 14
    /*! Size of text beside the main text, such as the info line. */
    readonly property int smallFontSize: fontSize - 1
    /*! Font of the menu bar, its menus and its applets. */
    property string barFontFamily: fontFamily
    /*! Size of the text there. */
    property int barFontSize: fontSize

    /*! Style of the active window's title in Desktop, and of dialogs everywhere: one of Titles.names(). */
    property string titleStyle: "lines"
    /*! The same in Strip and Grid. */
    property string tiledTitleStyle: "ink"

    /*! Radius of a window's corners. */
    property real corner: 9
    /*! Strength of shadows, from 0 to 1. */
    property real shadow: 0.22
    /*! Sheets of paper in a document's icon: 1, 2 or 3. */
    property int iconSheets: 2
    /*! Side of the icons on the desktop and in windows that show icons. Lists have small ones. */
    property int iconSize: 48

    /*! Draws everything in the \a colours of a theme, as Look.dressed returns them, until it is called again. */
    function wear(colours: var) {
        for (const colour of ["paper", "ink", "accent", "accentInk", "accentFaint", "dim", "frame"])
            theme[colour] = colours[colour];
        const palette = Palette.palette(colours);
        error = palette.red;
        warning = palette.orange;
    }
}
