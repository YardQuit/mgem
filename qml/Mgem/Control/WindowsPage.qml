// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*! Which window has the keyboard, and how windows stand and are framed. */
Page {
    id: page

    /*! The colours of the theme in use, as Look.theme returns them. */
    property var colours: Look.theme("{}", false).values

    title: qsTr("Windows")

    SettingChoice {
        page: page
        label: qsTr("Focus")
        words: qsTr("active hover mouse follow click")
        setting: "clickFocus"
        choices: [{ name: qsTr("By a click"), value: true }, { name: qsTr("Under the pointer"), value: false }]
    }

    SettingSlider {
        page: page
        label: qsTr("Dim the others")
        words: qsTr("inactive darker")
        setting: "dimOthers"
        unit: "%"
        zero: qsTr("Off")
    }
    SettingSlider { page: page; label: qsTr("Gap"); words: qsTr("space distance margin tiling"); setting: "gap" }

    SettingLine {
        page: page
        label: qsTr("Title bars")
        words: qsTr("strip grid decoration")
        Repeater {
            model: [{ name: qsTr("Strip"), setting: "stripTitles" }, { name: qsTr("Grid"), setting: "gridTitles" }]
            Button {
                required property var modelData
                objectName: modelData.setting
                text: modelData.name
                checked: page.values[modelData.setting]
                pixels: page.pixels
                onClicked: page.changed({ [modelData.setting]: !checked })
            }
        }
    }

    // In Firefox and Ladybird, from their next start.
    SettingChoice {
        page: page
        label: qsTr("Browsers' title")
        words: qsTr("firefox ladybird title bar")
        setting: "browserTitle"
        choices: [{ name: qsTr("Its own"), value: false }, { name: qsTr("MGEM's"), value: true }]
    }

    // In programs with a title bar of their own, from their next start.
    SettingChoice {
        page: page
        label: qsTr("Own buttons")
        fullName: qsTr("Programs' own buttons")
        words: qsTr("close box title bar minimize")
        setting: "ownClose"
        choices: [{ name: qsTr("Close"), value: true }, { name: qsTr("None"), value: false }]
    }

    // Around the active window where there are no title bars.
    SettingChoice { page: page; label: qsTr("Active frame"); words: qsTr("border focus"); setting: "activeFrame" }

    SettingColour {
        page: page
        label: qsTr("Its colour")
        fullName: qsTr("Active frame's colour")
        words: qsTr("border accent")
        setting: "frameColour"
        choices: [
            { name: qsTr("The theme's colour"), value: "theme" }, { name: qsTr("Ink"), value: "ink" },
            { name: qsTr("Blue"), value: "#2f6bff" }, { name: qsTr("Red"), value: "#d6336c" },
            { name: qsTr("Yellow"), value: "#f2b705" }
        ].map(choice => Object.assign(choice, { colour: Look.frameColourOf(choice.value, page.colours) }))
    }

    SettingSlider {
        page: page
        label: qsTr("Its width")
        fullName: qsTr("Active frame's width")
        words: qsTr("border thickness")
        setting: "frameWidth"
    }
}
