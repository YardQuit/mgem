// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*!
    The battery, the profile, and when the screens go off and the computer sleeps. The
    profile is the computer's: it changes at once and stays.
*/
Page {
    id: page

    /*! The battery and the profiles, in the form of the properties of Power. */
    property var power: ({})
    readonly property var battery: power.battery ?? null
    readonly property var profiles: power.profiles ?? []

    /*! Which times are shown, "mains" or "battery". At first those in use. */
    property string source: battery && power.onBattery ? "battery" : "mains"

    /*! Another profile was asked for. */
    signal profileAsked(name: string)

    function lasting(seconds: int): string {
        const minutes = Math.round(seconds / 60);
        return minutes < 60 ? qsTr("%1 min").arg(minutes)
            : qsTr("%1 h %2 min").arg(Math.floor(minutes / 60)).arg(minutes % 60);
    }

    title: qsTr("Power")
    words: qsTr("energy battery")

    SettingLine {
        offered: page.battery !== null
        page: page
        label: qsTr("Battery")
        words: qsTr("charge laptop")
        Label {
            objectName: "battery"
            y: page.pixels.snap((parent.height - height) / 2)
            text: {
                const cell = page.battery;
                if (!cell)
                    return "";
                const charge = qsTr("%1%").arg(cell.percent);
                if (cell.seconds < 60)
                    return cell.charging ? qsTr("%1, charging").arg(charge) : charge;
                return (cell.charging ? qsTr("%1, full in %2") : qsTr("%1, %2 left")).arg(charge).arg(page.lasting(cell.seconds));
            }
        }
    }

    SettingLine {
        page: page
        label: qsTr("Profile")
        fullName: qsTr("Power profile")
        words: qsTr("performance saver energy")
        Repeater {
            model: [{ name: qsTr("Saver"), value: "saver" }, { name: qsTr("Balanced"), value: "balanced" },
                { name: qsTr("Performance"), value: "performance" }].filter(choice => page.profiles.includes(choice.value))
            Button {
                required property var modelData
                objectName: "profile-" + modelData.value
                text: modelData.name
                checked: page.power.profile === modelData.value
                pixels: page.pixels
                onClicked: page.profileAsked(modelData.value)
            }
        }
        Label {
            visible: page.profiles.length === 0
            y: page.pixels.snap((parent.height - height) / 2)
            text: qsTr("This computer has none.")
        }
    }

    Rule { page: page }

    SettingLine {
        offered: page.battery !== null
        page: page
        label: qsTr("When unused")
        words: qsTr("idle mains battery")
        Repeater {
            model: [{ name: qsTr("On mains"), value: "mains" }, { name: qsTr("On battery"), value: "battery" }]
            Button {
                required property var modelData
                objectName: "source-" + modelData.value
                text: modelData.name
                checked: page.source === modelData.value
                pixels: page.pixels
                onClicked: page.source = modelData.value
            }
        }
    }

    component Wait: SettingSlider { page: page; unit: qsTr("min"); zero: qsTr("Never") }

    Wait { label: qsTr("Dim after"); words: qsTr("screen idle brightness"); setting: page.source + "Dim" }
    Wait { label: qsTr("Screen off"); words: qsTr("idle blank"); setting: page.source + "Off" }
    Wait { label: qsTr("Sleep after"); words: qsTr("suspend idle"); setting: page.source + "Sleep"; step: 5 }

    Rule { page: page }

    Wait { label: qsTr("Lock after"); words: qsTr("screen idle password"); setting: "lockAfter" }
    SettingChoice {
        page: page
        label: qsTr("Lock at sleep")
        words: qsTr("suspend password")
        setting: "sleepLocks"
    }
    SettingChoice {
        page: page
        label: qsTr("Power button")
        words: qsTr("shut down off")
        setting: "powerKey"
        choices: [{ name: qsTr("As the system"), value: "" }, { name: qsTr("Sleep"), value: "sleep" },
            { name: qsTr("Nothing"), value: "none" }]
    }
    SettingChoice {
        offered: page.battery !== null
        page: page
        label: qsTr("Closed lid")
        words: qsTr("laptop suspend sleep")
        setting: "lid"
        choices: [{ name: qsTr("As the system"), value: "" }, { name: qsTr("Nothing"), value: "none" }]
    }
}
