// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! A line with some colours to choose from, and a button for one's own. */
SettingLine {
    id: line

    /*! The name of the setting. */
    required property string setting
    /*! The choices, each with its \c name, its \c value and the \c colour that stands for. */
    property var choices: []

    readonly property string value: page.values[setting]
    readonly property bool own: !choices.some(choice => choice.value === value)

    // Closer than buttons, so that a line with one more for a colour of one's own still fits.
    spacing: 6

    Repeater {
        model: line.own ? line.choices.concat({ name: qsTr("Your own"), value: line.value, colour: line.value }) : line.choices
        Dot {
            required property var modelData
            objectName: line.setting + "-" + modelData.value
            name: modelData.name
            purpose: line.fullName
            colour: modelData.colour
            chosen: line.value === modelData.value
            pixels: line.page.pixels
            onClicked: line.page.changed({ [line.setting]: modelData.value })
        }
    }

    Button {
        objectName: line.setting + "-own"
        text: qsTr("Own...")
        pixels: line.page.pixels
        onClicked: line.page.colourRequested(line.setting)
    }
}
