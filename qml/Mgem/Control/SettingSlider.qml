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
    /*! The limits of the setting, as Look.limits returns them. */
    property var limits: Look.limits(setting)
    /*! The room for the number or the word at the right. */
    property real amountWidth: page.pixels.snap(Theme.fontSize * 4.5)

    readonly property int value: source.values[setting]
    // A setting that can be off has 0 one step below the smallest number.
    readonly property int lowest: limits.off ? limits.from - step : limits.from

    Slider {
        objectName: line.setting
        width: parent.width - line.amountWidth - 18
        height: line.page.lineHeight
        label: line.label
        value: line.limits.off && line.value === 0 ? line.lowest : line.value
        from: line.lowest
        to: line.limits.to
        step: line.step
        pixels: line.page.pixels
        onMoved: value => line.source.changed({ [line.setting]: value < line.limits.from ? 0 : value })
    }

    LineText {
        width: line.amountWidth
        page: line.page
        horizontalAlignment: Text.AlignRight
        text: line.value === 0 && line.zero !== "" ? line.zero : (line.value + " " + line.unit).trim()
    }
}
