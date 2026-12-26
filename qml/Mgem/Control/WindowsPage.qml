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
        choices: [{ name: qsTr("Under the pointer"), value: false }, { name: qsTr("By a click"), value: true }]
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

    // Around the active window where there are no title bars.
    SettingChoice { page: page; label: qsTr("Active frame"); setting: "activeFrame" }

    SettingLine {
        page: page
        label: qsTr("Its colour")
        Repeater {
            model: [
                { name: qsTr("The theme's colour"), value: "theme" }, { name: qsTr("Ink"), value: "ink" },
                { name: qsTr("Blue"), value: "#2f6bff" }, { name: qsTr("Red"), value: "#d6336c" },
                { name: qsTr("Yellow"), value: "#f2b705" }
            ]
            Dot {
                required property var modelData
                objectName: "frame-" + modelData.value
                name: modelData.name
                colour: Look.frameColourOf(modelData.value, page.colours)
                chosen: page.values.frameColour === modelData.value
                pixels: page.pixels
                onClicked: page.changed({ frameColour: modelData.value })
            }
        }
    }

    SettingSlider { page: page; label: qsTr("Its width"); setting: "frameWidth" }
}
