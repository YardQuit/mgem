// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! The fonts and their sizes: that of the system, and those that can be others than it. */
Page {
    id: page

    /*! A font for a \a setting is to be chosen from the list. */
    signal fontRequested(setting: string)

    title: qsTr("Fonts")
    words: qsTr("typeface letters text")

    component FontLine: SettingLine {
        id: line

        required property string setting
        /*! What the button says when no font is chosen. */
        property string unset: qsTr("As the system")

        page: page
        Button {
            objectName: line.setting
            width: parent.width - 4
            text: page.values[line.setting] || line.unset
            pixels: page.pixels
            Accessible.name: line.fullName + ": " + text
            onClicked: page.fontRequested(line.setting)
        }
    }

    component SizeLine: SettingSlider {
        page: page
        label: qsTr("Size")
        words: qsTr("letters text bigger smaller")
        zero: qsTr("As system")
        amountWidth: page.pixels.snap(Theme.fontSize * 6)
    }

    FontLine {
        label: qsTr("System")
        fullName: qsTr("Font")
        words: qsTr("windows menus")
        setting: "font"
    }
    SizeLine { fullName: qsTr("Font size"); setting: "fontSize" }

    Rule { page: page }

    FontLine {
        label: qsTr("Menu bar")
        fullName: qsTr("Menu bar font")
        words: qsTr("top panel clock applets")
        setting: "barFont"
    }
    SizeLine { fullName: qsTr("Menu bar font size"); setting: "barFontSize" }

    Rule { page: page }

    FontLine {
        label: qsTr("Terminal")
        fullName: qsTr("Terminal font")
        words: qsTr("kitty console shell monospace")
        setting: "terminalFont"
    }
    SizeLine { fullName: qsTr("Terminal font size"); setting: "terminalFontSize" }

    Rule { page: page }

    FontLine {
        label: qsTr("Fixed width")
        fullName: qsTr("Fixed-width font")
        words: qsTr("monospace code programs")
        setting: "fixedFont"
    }
    SizeLine { fullName: qsTr("Fixed-width font size"); setting: "fixedFontSize" }

    Rule { page: page }

    FontLine {
        label: qsTr("Documents")
        fullName: qsTr("Document font")
        words: qsTr("reading programs")
        setting: "documentFont"
        unset: qsTr("The computer's own")
    }
    SizeLine {
        fullName: qsTr("Document font size")
        setting: "documentFontSize"
        // The computer's own font keeps its own size.
        offered: page.values.documentFont !== ""
    }
}
