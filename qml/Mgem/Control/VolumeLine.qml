// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A line with a slider and a Mute button for a device or a program that plays. */
SettingLine {
    id: line

    /*! What is set, in the form that Sound has it, or null. */
    property var entry: null
    /*! The beginning of the object names of the slider and the button. */
    required property string name

    /*! The \c volume or \c muted of \l entry was asked for. */
    signal asked(changes: var)

    readonly property int volume: Math.round(entry?.volume ?? 0)
    readonly property real amountWidth: page.pixels.snap(Theme.fontSize * 3)

    enabled: entry !== null

    Slider {
        objectName: line.name + "Volume"
        width: parent.width - line.amountWidth - mute.width - 2 * line.spacing - 4
        height: parent.height
        label: line.label
        // Some programs make it louder than 100 percent.
        value: Math.min(to, line.volume)
        pixels: line.page.pixels
        onMoved: value => line.asked({ volume: value })
    }

    Label {
        width: line.amountWidth
        y: line.page.pixels.snap((parent.height - height) / 2)
        horizontalAlignment: Text.AlignRight
        text: line.entry ? line.volume + "%" : ""
    }

    Button {
        id: mute
        objectName: line.name + "Mute"
        text: qsTr("Mute")
        checked: line.entry?.muted ?? false
        pixels: line.page.pixels
        onClicked: line.asked({ muted: !checked })
    }
}
