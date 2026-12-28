// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! The pointer, the mouse and the touchpad. */
Page {
    id: page

    title: qsTr("Pointer")
    words: qsTr("mouse touchpad")

    SettingSlider {
        page: page
        label: qsTr("Speed")
        fullName: qsTr("Pointer speed")
        words: qsTr("mouse cursor sensitivity")
        setting: "pointerSpeed"
        unit: ""
    }
    SettingChoice {
        page: page
        label: qsTr("Acceleration")
        fullName: qsTr("Pointer acceleration")
        words: qsTr("mouse cursor")
        setting: "pointerAcceleration"
    }
    SettingChoice {
        page: page
        label: qsTr("Main button")
        words: qsTr("mouse left right handed")
        setting: "leftHanded"
        choices: [{ name: qsTr("Left"), value: false }, { name: qsTr("Right"), value: true }]
    }
    SettingChoice {
        page: page
        label: qsTr("Open with")
        fullName: qsTr("Open icons with")
        words: qsTr("mouse double single click")
        setting: "oneClick"
        choices: [{ name: qsTr("Two clicks"), value: false }, { name: qsTr("One click"), value: true }]
    }
    SettingSlider {
        page: page
        label: qsTr("Hide when still")
        fullName: qsTr("Hide the pointer when still")
        words: qsTr("mouse cursor")
        setting: "hidePointer"
        unit: "s"
        zero: qsTr("Never")
    }
    SettingChoice {
        page: page
        label: qsTr("Hide in typing")
        fullName: qsTr("Hide the pointer in typing")
        words: qsTr("mouse cursor")
        setting: "hidePointerTyping"
    }
    SettingChoice {
        page: page
        label: qsTr("Wheel moves")
        words: qsTr("mouse natural scroll direction")
        setting: "mouseNatural"
        choices: [{ name: qsTr("The view"), value: false }, { name: qsTr("The contents"), value: true }]
    }

    Rule { page: page }

    SettingChoice {
        page: page
        label: qsTr("Touchpad moves")
        words: qsTr("natural scroll direction trackpad")
        setting: "padNatural"
        choices: [{ name: qsTr("The view"), value: false }, { name: qsTr("The contents"), value: true }]
    }
    SettingChoice { page: page; label: qsTr("Tap to click"); words: qsTr("touchpad trackpad"); setting: "padTap" }
    SettingChoice { page: page; label: qsTr("Tap to drag"); words: qsTr("touchpad trackpad"); setting: "padDrag" }
    SettingChoice { page: page; label: qsTr("Drag lock"); words: qsTr("touchpad trackpad"); setting: "padDragLock" }
    SettingChoice {
        page: page
        label: qsTr("Off in typing")
        fullName: qsTr("Touchpad off in typing")
        words: qsTr("trackpad palm disable")
        setting: "padOffTyping"
    }
}
