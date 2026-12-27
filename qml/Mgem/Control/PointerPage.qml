// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! The pointer, the mouse and the touchpad. */
Page {
    id: page

    title: qsTr("Pointer")

    SettingSlider { page: page; label: qsTr("Speed"); setting: "pointerSpeed"; unit: "" }
    SettingChoice { page: page; label: qsTr("Acceleration"); setting: "pointerAcceleration" }
    SettingChoice {
        page: page
        label: qsTr("Main button")
        setting: "leftHanded"
        choices: [{ name: qsTr("Left"), value: false }, { name: qsTr("Right"), value: true }]
    }
    SettingChoice {
        page: page
        label: qsTr("Open with")
        setting: "oneClick"
        choices: [{ name: qsTr("Two clicks"), value: false }, { name: qsTr("One click"), value: true }]
    }
    SettingSlider {
        page: page
        label: qsTr("Hide when still")
        setting: "hidePointer"
        unit: "s"
        zero: qsTr("Never")
    }
    SettingChoice { page: page; label: qsTr("Hide in typing"); setting: "hidePointerTyping" }
    SettingChoice {
        page: page
        label: qsTr("Wheel moves")
        setting: "mouseNatural"
        choices: [{ name: qsTr("The view"), value: false }, { name: qsTr("The contents"), value: true }]
    }

    Rule { page: page }

    SettingChoice {
        page: page
        label: qsTr("Touchpad moves")
        setting: "padNatural"
        choices: [{ name: qsTr("The view"), value: false }, { name: qsTr("The contents"), value: true }]
    }
    SettingChoice { page: page; label: qsTr("Tap to click"); setting: "padTap" }
    SettingChoice { page: page; label: qsTr("Tap to drag"); setting: "padDrag" }
    SettingChoice { page: page; label: qsTr("Drag lock"); setting: "padDragLock" }
    SettingChoice { page: page; label: qsTr("Off in typing"); setting: "padOffTyping" }
}
