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
        words: qsTr("12 24 am pm time format")
        setting: "clockHours"
        choices: [{ name: qsTr("As the region"), value: "" }, { name: qsTr("24"), value: "24" },
            { name: qsTr("12"), value: "12" }]
    }
    SettingChoice {
        page: page
        label: qsTr("Seconds")
        fullName: qsTr("Seconds in the clock")
        words: qsTr("time")
        setting: "clockSeconds"
    }
    SettingChoice {
        page: page
        label: qsTr("Date")
        fullName: qsTr("Date in the clock")
        words: qsTr("day menu bar")
        setting: "clockDate"
    }
    SettingChoice { page: page; label: qsTr("Week number"); words: qsTr("calendar"); setting: "clockWeek" }
    SettingChoice {
        page: page
        label: qsTr("Week begins")
        words: qsTr("first day monday sunday calendar")
        setting: "weekStart"
        choices: [{ name: qsTr("As the region"), value: "" }, { name: qsTr("Mon"), value: "monday" },
            { name: qsTr("Sat"), value: "saturday" }, { name: qsTr("Sun"), value: "sunday" }]
    }
}
