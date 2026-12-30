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

    /*! The programs that run or have run in the background, as SeenPrograms has them. */
    property var background: []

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

    SettingChoice {
        page: page
        setting: "deskWord"
        label: qsTr("First menu")
        words: qsTr("logo icon stone desk word retro")
        choices: [{ name: qsTr("Logo"), value: false }, { name: qsTr("Desk"), value: true }]
    }

    Part { label: qsTr("Workspaces"); words: qsTr("numbers desktops"); part: "workspaces" }
    Part {
        label: qsTr("Notices")
        fullName: qsTr("Notices in the menu bar")
        words: qsTr("bell notifications unread")
        part: "notices"
    }
    Part { label: qsTr("Keyboard layout"); words: qsTr("menu bar"); part: "layout" }
    Part { label: qsTr("VPN"); fullName: qsTr("VPN in the menu bar"); words: qsTr("tunnel network"); part: "vpn" }
    Part { label: qsTr("Volume"); fullName: qsTr("Volume in the menu bar"); words: qsTr("sound speaker"); part: "volume" }
    Part { label: qsTr("Battery"); fullName: qsTr("Battery in the menu bar"); words: qsTr("power charge"); part: "battery" }
    Part { label: qsTr("Clock"); fullName: qsTr("Clock in the menu bar"); words: qsTr("time date"); part: "clock" }
    Part { label: qsTr("Stay awake"); fullName: qsTr("Stay awake in the menu bar"); words: qsTr("sleep"); part: "awake" }

    Part {
        label: qsTr("Background")
        fullName: qsTr("Programs in the background")
        words: qsTr("menu bar icons tray steam discord")
        part: "background"
    }

    Repeater {
        // One that a choice was made for is there too when it has not been seen for long.
        model: page.background.concat(page.values.background
            .filter(one => !page.background.some(seen => seen.key === one.name)).map(one => ({ key: one.name, name: one.name })))
        SettingChoice {
            required property var modelData
            page: page
            setting: "background-" + modelData.key
            offered: !Look.hides(page.values, "background")
            label: modelData.name
            fullName: qsTr("%1 in the background").arg(modelData.name)
            words: qsTr("menu bar icon tray")
            chosen: Look.placeOf(page.values, modelData.key)
            choices: [{ name: qsTr("In the bar"), value: "bar" }, { name: qsTr("Behind the arrow"), value: "list" },
                { name: qsTr("Hidden"), value: "hidden" }]
            ask: place => page.changed({ background: Look.withPlace(page.values, modelData.key, place) })
        }
    }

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
