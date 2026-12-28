// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! What the clock in the menu bar shows, and how times are written in all of MGEM. */
Page {
    id: page

    title: qsTr("Clock")

    SettingChoice {
        page: page
        label: qsTr("Hours")
        setting: "clockHours"
        choices: [{ name: qsTr("As the region"), value: "" }, { name: qsTr("24"), value: "24" },
            { name: qsTr("12"), value: "12" }]
    }
    SettingChoice { page: page; label: qsTr("Seconds"); setting: "clockSeconds" }
    SettingChoice { page: page; label: qsTr("Date"); setting: "clockDate" }
    SettingChoice { page: page; label: qsTr("Week number"); setting: "clockWeek" }
    SettingChoice {
        page: page
        label: qsTr("Week begins")
        setting: "weekStart"
        choices: [{ name: qsTr("As the region"), value: "" }, { name: qsTr("Mon"), value: "monday" },
            { name: qsTr("Sat"), value: "saturday" }, { name: qsTr("Sun"), value: "sunday" }]
    }
}
