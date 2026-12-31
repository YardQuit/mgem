// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Region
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
        label: qsTr("Time")
        fullName: qsTr("Time in the clock")
        words: qsTr("hours minutes hide menu bar")
        setting: "clockTime"
        chosen: Format.timed(page.values)
        // Not both the time and the date can be left out.
        choices: [{ name: qsTr("On"), value: true }, { name: qsTr("Off"), value: false, off: !page.values.clockDate }]
    }
    SettingChoice {
        page: page
        label: qsTr("Seconds")
        fullName: qsTr("Seconds in the clock")
        words: qsTr("time")
        setting: "clockSeconds"
        offered: Format.timed(page.values)
    }
    SettingChoice {
        page: page
        label: qsTr("Date")
        fullName: qsTr("Date in the clock")
        words: qsTr("day hide menu bar")
        setting: "clockDate"
        // With both off in the file the time is there, and is written so, or it would go as the date comes.
        ask: value => page.changed(page.values.clockDate || page.values.clockTime ? { clockDate: value }
            : { clockDate: value, clockTime: true })
        choices: [{ name: qsTr("On"), value: true }, { name: qsTr("Off"), value: false, off: !page.values.clockTime }]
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
