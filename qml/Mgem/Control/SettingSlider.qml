// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*! A line with a slider for a setting that is a number. */
SettingLine {
    id: line

    /*! The name of the setting. */
    required property string setting
    property string unit: "px"
    /*! The number is changed by this much at a time. */
    property int step: 1
    /*! Shown in place of the number 0, if there is a word for it. */
    property string zero

    readonly property int value: page.values[setting]
    readonly property real amountWidth: page.pixels.snap(Theme.fontSize * 4.5)

    Slider {
        objectName: line.setting
        width: parent.width - line.amountWidth - 18
        height: parent.height
        label: line.label
        value: line.value
        from: Look.limits(line.setting).from
        to: Look.limits(line.setting).to
        step: line.step
        pixels: line.page.pixels
        onMoved: value => line.page.changed({ [line.setting]: value })
    }

    Label {
        width: line.amountWidth
        y: line.page.pixels.snap((parent.height - height) / 2)
        horizontalAlignment: Text.AlignRight
        text: line.value === 0 && line.zero !== "" ? line.zero : (line.value + " " + line.unit).trim()
    }
}
