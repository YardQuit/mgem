// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! How a key repeats that is held down. */
Page {
    id: page

    title: qsTr("Keyboard")

    SettingSlider { page: page; label: qsTr("Repeat after"); setting: "repeatDelay"; unit: "ms"; step: 10 }
    SettingSlider { page: page; label: qsTr("Repeat speed"); setting: "repeatRate"; unit: "/s" }
}
