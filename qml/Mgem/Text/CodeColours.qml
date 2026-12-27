// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import org.kde.syntaxhighlighting

/*! Colours for code, by KDE's library. It is loaded only where that is installed. */
SyntaxHighlighter {
    /*! The name of the file, which tells the language. */
    property string name
    property bool dark: false

    definition: Repository.definitionForFileName(name)
    theme: Repository.defaultTheme(dark ? Repository.DarkTheme : Repository.LightTheme)
}
