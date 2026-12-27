// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! The sound. A change is made at once and stays, as one with the menu bar does. */
Page {
    id: page

    /*! What shows how loud the microphone is. */
    readonly property alias meter: level

    /*! The devices and programs, in the form of the properties of Sound. */
    property var sound: ({})
    readonly property var programs: sound.programs ?? []

    /*! Another device is to be chosen from the list, for "output" or "input". */
    signal deviceRequested(kind: string)
    /*! The \c volume or \c muted of the device or program with this \a id was asked for. */
    signal asked(id: int, changes: var)

    title: qsTr("Sound")

    component DeviceLine: SettingLine {
        id: device

        required property string kind
        readonly property var entry: page.sound[kind] ?? null

        page: page
        Button {
            objectName: device.kind
            width: parent.width - 4
            text: device.entry?.title ?? qsTr("None found")
            enabled: (page.sound[device.kind + "s"] ?? []).length > 0
            pixels: page.pixels
            onClicked: page.deviceRequested(device.kind)
        }
    }

    DeviceLine { label: qsTr("Output"); kind: "output" }
    VolumeLine {
        page: page
        label: qsTr("Volume")
        name: "output"
        entry: page.sound.output ?? null
        onAsked: changes => page.asked(entry.id, changes)
    }
    SettingSlider { page: page; label: qsTr("Wheel step"); setting: "volumeStep"; unit: "%" }

    Rule { page: page }

    DeviceLine { label: qsTr("Input"); kind: "input" }
    VolumeLine {
        page: page
        label: qsTr("Volume")
        name: "input"
        entry: page.sound.input ?? null
        onAsked: changes => page.asked(entry.id, changes)
    }
    SettingLine {
        page: page
        label: qsTr("Level")
        Rectangle {
            width: parent.width - 4
            height: page.pixels.snap(10)
            y: page.pixels.snap((parent.height - height) / 2)
            color: Theme.paper
            border.width: page.pixels.line
            border.color: Theme.ink
            Rectangle {
                id: level
                objectName: "level"
                width: page.pixels.snap(parent.width * (page.sound.level ?? 0))
                height: parent.height
                color: Theme.ink
            }
        }
    }

    Rule { page: page }

    Label {
        width: page.width
        text: page.programs.length > 0 ? qsTr("Programs that play now:") : qsTr("No program plays anything now.")
        elide: Text.ElideRight
    }

    Repeater {
        // By number, so that a slider stays while it is moved.
        model: page.programs.length
        VolumeLine {
            required property int index
            page: page
            label: entry?.title ?? ""
            name: "program" + index
            entry: page.programs[index] ?? null
            onAsked: changes => page.asked(entry.id, changes)
        }
    }
}
