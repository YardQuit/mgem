// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! A line with a button for each value that a setting can have. */
SettingLine {
    id: line

    /*! The name of the setting. */
    required property string setting
    /*! The value that is shown as chosen. */
    property var chosen: source.values[setting]
    /*! The choices, each with its \c name on the button and its \c value, and \c off for one that cannot be had. */
    property var choices: [{ name: qsTr("On"), value: true }, { name: qsTr("Off"), value: false }]
    /*! Asks for a value. */
    property var ask: value => source.changed({ [setting]: value })

    Repeater {
        model: line.choices
        Button {
            required property var modelData
            objectName: line.setting + "-" + modelData.value
            text: modelData.name
            checked: line.chosen === modelData.value
            enabled: !modelData.off
            pixels: line.page.pixels
            onClicked: line.ask(modelData.value)
        }
    }
}
