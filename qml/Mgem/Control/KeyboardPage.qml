// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*! The layouts of the keyboard, some keys with a second use, and how a key repeats that is held down. */
Page {
    id: page

    /*! The keyboard of the computer, as Keyboard.computer returns it. */
    property var computer: Keyboard.computer("", "")
    /*! The layouts there are, as Keyboard.known returns them. */
    property var known: []

    /*! Another layout is to be chosen from the list. */
    signal layoutRequested

    readonly property var inUse: Keyboard.inUse(values, computer)

    function save(layouts: var) {
        changed({ layouts: layouts.join(",") });
    }

    title: qsTr("Keyboard")

    Repeater {
        model: page.inUse.layouts.length

        SettingLine {
            id: line
            required property int index
            readonly property string layout: page.inUse.layouts[index] ?? ""

            page: page
            label: index === 0 ? qsTr("Layouts") : ""
            words: qsTr("language input typing")

            Label {
                objectName: "layout" + line.index
                width: parent.width - buttons.width - 10
                y: page.pixels.snap((parent.height - height) / 2)
                text: page.known.find(item => item.value === line.layout)?.name ?? line.layout
                elide: Text.ElideRight
            }

            Row {
                id: buttons
                spacing: 8
                Button {
                    objectName: "up" + line.index
                    visible: line.index > 0
                    text: qsTr("Up")
                    pixels: page.pixels
                    onClicked: {
                        const layouts = page.inUse.layouts.slice();
                        layouts.splice(line.index - 1, 0, ...layouts.splice(line.index, 1));
                        page.save(layouts);
                    }
                }
                Button {
                    objectName: "remove" + line.index
                    visible: page.inUse.layouts.length > 1
                    text: qsTr("Remove")
                    pixels: page.pixels
                    onClicked: page.save(page.inUse.layouts.filter((_, index) => index !== line.index))
                }
            }
        }
    }

    SettingLine {
        page: page
        Button {
            objectName: "addLayout"
            text: qsTr("Add...")
            enabled: page.inUse.layouts.length < Keyboard.most
            pixels: page.pixels
            onClicked: page.layoutRequested()
        }
        Button {
            objectName: "computerLayouts"
            text: qsTr("The computer's")
            checked: page.values.layouts === ""
            pixels: page.pixels
            onClicked: page.changed({ layouts: "" })
        }
    }

    SettingChoice {
        page: page
        offered: page.inUse.layouts.length > 1
        label: qsTr("Switch with")
        fullName: qsTr("Switch layouts with")
        words: qsTr("language layout")
        setting: "layoutSwitch"
        chosen: Keyboard.chosen(setting, page.inUse.options)
        choices: [{ name: qsTr("Alt+Shift"), value: "grp:alt_shift_toggle" },
            { name: qsTr("Ctrl+Shift"), value: "grp:ctrl_shift_toggle" },
            { name: qsTr("Caps Lock"), value: "grp:caps_toggle" }]
    }

    SettingChoice {
        page: page
        label: qsTr("Caps Lock is")
        words: qsTr("ctrl escape remap")
        setting: "capsLock"
        chosen: Keyboard.chosen(setting, page.inUse.options)
        choices: [{ name: qsTr("Caps Lock"), value: "none" }, { name: qsTr("Ctrl"), value: "ctrl:nocaps" },
            { name: qsTr("Escape"), value: "caps:escape" }]
    }

    // Pressed before two keys, it makes one letter of them: ' and e give é.
    SettingChoice {
        page: page
        label: qsTr("Compose key")
        words: qsTr("accents letters")
        setting: "composeKey"
        chosen: Keyboard.chosen(setting, page.inUse.options)
        choices: [{ name: qsTr("None"), value: "none" }, { name: qsTr("Right Alt"), value: "compose:ralt" },
            { name: qsTr("Menu"), value: "compose:menu" }]
    }

    Rule { page: page }

    SettingSlider {
        page: page
        label: qsTr("Repeat after")
        words: qsTr("delay key")
        setting: "repeatDelay"
        unit: "ms"
        step: 10
    }
    SettingSlider {
        page: page
        label: qsTr("Repeat speed")
        words: qsTr("rate key")
        setting: "repeatRate"
        unit: "/s"
    }
}
