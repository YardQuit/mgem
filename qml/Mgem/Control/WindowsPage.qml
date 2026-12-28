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
        setting: "clickFocus"
        choices: [{ name: qsTr("By a click"), value: true }, { name: qsTr("Under the pointer"), value: false }]
    }

    SettingSlider { page: page; label: qsTr("Dim the others"); setting: "dimOthers"; unit: "%"; zero: qsTr("Off") }
    SettingSlider { page: page; label: qsTr("Gap"); setting: "gap" }

    SettingLine {
        page: page
        label: qsTr("Title bars")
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

    // From the next start of Firefox.
    SettingChoice {
        page: page
        label: qsTr("Firefox's title")
        setting: "firefoxTitle"
        choices: [{ name: qsTr("Its own"), value: false }, { name: qsTr("MGEM's"), value: true }]
    }

    // In programs with a title bar of their own, from their next start.
    SettingChoice {
        page: page
        label: qsTr("Own buttons")
        setting: "ownClose"
        choices: [{ name: qsTr("Close"), value: true }, { name: qsTr("None"), value: false }]
    }

    // Around the active window where there are no title bars.
    SettingChoice { page: page; label: qsTr("Active frame"); setting: "activeFrame" }

    SettingColour {
        page: page
        label: qsTr("Its colour")
        setting: "frameColour"
        choices: [
            { name: qsTr("The theme's colour"), value: "theme" }, { name: qsTr("Ink"), value: "ink" },
            { name: qsTr("Blue"), value: "#2f6bff" }, { name: qsTr("Red"), value: "#d6336c" },
            { name: qsTr("Yellow"), value: "#f2b705" }
        ].map(choice => Object.assign(choice, { colour: Look.frameColourOf(choice.value, page.colours) }))
    }

    SettingSlider { page: page; label: qsTr("Its width"); setting: "frameWidth" }
}
