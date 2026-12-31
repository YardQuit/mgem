// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! A line to choose whether one thing among several follows the value for all or has its own. */
SettingLine {
    id: line

    /*! What the buttons are found by: this, "-", and whether it is the one for its own. */
    required property string name
    /*! Whether it has its own. */
    required property bool own

    /*! It is to have its \a own value, or that for all. */
    signal asked(own: bool)

    Repeater {
        model: [{ name: qsTr("That for all"), value: false }, { name: qsTr("Its own"), value: true }]
        Button {
            required property var modelData
            objectName: line.name + "-" + modelData.value
            text: modelData.name
            checked: line.own === modelData.value
            pixels: line.page.pixels
            onClicked: line.asked(modelData.value)
        }
    }
}
