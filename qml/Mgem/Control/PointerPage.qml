// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! The pointer, the mouse and the touchpad. */
Page {
    id: page

    /*! The pointing devices, as PointerRules.all returns them. */
    property var devices: []
    /*! The device whose settings are shown, or undefined when there is none. */
    property var device
    // It is held on to, so that one that is plugged in does not take its place.
    onDevicesChanged: show(device?.name ?? "")

    /*! Shows the settings of the device with this \a name, or else of the first that has its own. */
    function show(name: string) {
        device = devices.find(device => device.name === name)
            ?? devices.find(device => values.pointers.some(own => own.name === device.name)) ?? devices[0];
    }

    /*! Another device is to be chosen from the list. */
    signal deviceRequested

    // The settings of the device: its own, or else those it follows.
    QtObject {
        id: own
        readonly property var kept: page.values.pointers.find(one => one.name === page.device?.name)
        readonly property var values: kept ?? {
            name: page.device?.name ?? "", pointerSpeed: page.values.pointerSpeed,
            pointerAcceleration: page.values.pointerAcceleration, leftHanded: page.values.leftHanded,
            natural: page.device?.pad ? page.values.padNatural : page.values.mouseNatural
        }

        signal changed(changes: var)
        onChanged: changes => keep([Object.assign({}, values, changes)])

        // Puts a list, with one entry or none, in the place of what the device has.
        function keep(entries: var) {
            page.changed({ pointers: page.values.pointers.filter(one => one.name !== values.name).concat(entries) });
        }
    }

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

    Rule { page: page; visible: page.devices.length > 0 }

    SettingLine {
        offered: page.devices.length > 0
        page: page
        label: qsTr("Device")
        fullName: qsTr("Pointing device")
        words: qsTr("each mouse touchpad trackpad trackpoint trackball own separate")
        Button {
            objectName: "device"
            width: parent.width - 4
            text: page.device?.title ?? ""
            pixels: page.pixels
            onClicked: page.deviceRequested()
        }
    }
    Label {
        objectName: "deviceAway"
        width: page.width
        visible: page.device?.connected === false
        text: qsTr("It is not connected. Its settings are kept.")
        wrapMode: Text.Wrap
    }
    SettingLine {
        offered: page.devices.length > 0
        page: page
        label: qsTr("Settings")
        fullName: qsTr("Settings for one device")
        words: qsTr("each mouse touchpad trackpad own separate")
        Repeater {
            model: [{ name: qsTr("Those for all"), value: false }, { name: qsTr("Its own"), value: true }]
            Button {
                required property var modelData
                objectName: "own-" + modelData.value
                text: modelData.name
                checked: !!own.kept === modelData.value
                pixels: page.pixels
                onClicked: own.keep(modelData.value ? [own.values] : [])
            }
        }
    }
    SettingSlider {
        objectName: "ownSpeed"
        offered: !!own.kept
        page: page
        source: own
        label: qsTr("Speed")
        fullName: qsTr("Speed of the device")
        words: qsTr("mouse touchpad cursor sensitivity own")
        setting: "pointerSpeed"
        unit: ""
    }
    SettingChoice {
        objectName: "ownAcceleration"
        offered: !!own.kept
        page: page
        source: own
        label: qsTr("Acceleration")
        fullName: qsTr("Acceleration of the device")
        words: qsTr("mouse touchpad cursor own")
        setting: "pointerAcceleration"
    }
    SettingChoice {
        objectName: "ownButton"
        offered: !!own.kept
        page: page
        source: own
        label: qsTr("Main button")
        fullName: qsTr("Main button of the device")
        words: qsTr("mouse touchpad left right handed own")
        setting: "leftHanded"
        choices: [{ name: qsTr("Left"), value: false }, { name: qsTr("Right"), value: true }]
    }
    SettingChoice {
        objectName: "ownScrolling"
        offered: !!own.kept
        page: page
        source: own
        label: qsTr("Scrolling moves")
        fullName: qsTr("Scrolling with the device moves")
        words: qsTr("mouse touchpad wheel natural direction own")
        setting: "natural"
        choices: [{ name: qsTr("The view"), value: false }, { name: qsTr("The contents"), value: true }]
    }
}
