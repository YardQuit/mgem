// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import org.kde.syntaxhighlighting

/*! Colours for code, by KDE's library. It is loaded only where that is installed. */
SyntaxHighlighter {
    /*! The name of the file, which tells the language. */
    property string name
    property bool dark: false

    definition: Repository.definitionForFileName(name)
    // Without MGEM's own, which bin/mgem-text lets the library find, it is one of the library's.
    readonly property var own: Repository.theme(dark ? "MGEM dark" : "MGEM light")
    theme: own.name ? own : Repository.defaultTheme(dark ? Repository.DarkTheme : Repository.LightTheme)
}
