// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*! What the menu bar shows beside the menus, part by part. */
Page {
    id: page

    /*! The applets that are installed, by the names of their folders, as AppletList has them. */
    property var applets: []

    title: qsTr("Menu bar")
    words: qsTr("top panel hide show")

    component Part: SettingChoice {
        id: line

        /*! The name of the part in barHidden. */
        required property string part

        page: page
        setting: part
        chosen: !Look.hides(page.values, part)
        ask: shown => page.changed({ barHidden: Look.withPart(page.values, part, shown) })
    }

    Part { label: qsTr("Workspaces"); words: qsTr("numbers desktops"); part: "workspaces" }
    Part { label: qsTr("Keyboard layout"); words: qsTr("menu bar"); part: "layout" }
    Part { label: qsTr("VPN"); fullName: qsTr("VPN in the menu bar"); words: qsTr("tunnel network"); part: "vpn" }
    Part { label: qsTr("Volume"); fullName: qsTr("Volume in the menu bar"); words: qsTr("sound speaker"); part: "volume" }
    Part { label: qsTr("Battery"); fullName: qsTr("Battery in the menu bar"); words: qsTr("power charge"); part: "battery" }
    Part { label: qsTr("Clock"); fullName: qsTr("Clock in the menu bar"); words: qsTr("time date"); part: "clock" }
    Part { label: qsTr("Stay awake"); fullName: qsTr("Stay awake in the menu bar"); words: qsTr("sleep"); part: "awake" }

    Repeater {
        model: page.applets
        Part {
            required property string modelData
            page: page
            label: modelData
            fullName: qsTr("%1 applet").arg(modelData)
            words: qsTr("menu bar applet")
            part: "applet:" + modelData
        }
    }
}
