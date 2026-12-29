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

    /*! Returns the choices for \a setting, the colour of a frame. The first is the theme's and has the name \a usual. */
    function frameColours(setting: string, usual: string): var {
        return [
            { name: usual, value: "theme" }, { name: qsTr("Ink"), value: "ink" }, { name: qsTr("Blue"), value: "#2f6bff" },
            { name: qsTr("Red"), value: "#d6336c" }, { name: qsTr("Yellow"), value: "#f2b705" }
        ].map(choice => Object.assign(choice, { colour: Look.colourOf(setting, choice.value, page.colours) }))
    }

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

    // In Desktop, and of dialogs and accessories everywhere.
    SettingTitle {
        page: page
        label: qsTr("Active title")
        fullName: qsTr("Active window's title")
        words: qsTr("window title bar style pattern lines dialogs")
        setting: "titleStyle"
    }

    SettingTitle {
        page: page
        label: qsTr("Strip and Grid")
        fullName: qsTr("Active window's title in Strip and Grid")
        words: qsTr("window title bar style pattern lines tiling")
        setting: "tiledTitleStyle"
        offered: page.values.stripTitles || page.values.gridTitles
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
        choices: page.frameColours("frameColour", qsTr("The theme's colour"))
    }

    SettingSlider {
        page: page
        label: qsTr("Its width")
        fullName: qsTr("Active frame's width")
        words: qsTr("border thickness")
        setting: "frameWidth"
    }

    // These are as wide, so that nothing moves when the focus does. None leaves the room for one.
    SettingColour {
        page: page
        label: qsTr("Other frames")
        fullName: qsTr("Other frames' colour")
        words: qsTr("border inactive hide width")
        setting: "otherFrames"
        choices: page.frameColours("otherFrames", qsTr("The theme's grey"))
            .concat({ name: qsTr("None"), value: "none", colour: "transparent" })
    }
}
