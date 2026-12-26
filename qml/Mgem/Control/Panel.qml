// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*!
    The settings with their sliders and buttons. It says what was asked for and
    shows \l values; ControlWindow does the rest.
*/
Item {
    id: panel

    /*! The settings, as Look.settings returns them. */
    property var values: Look.settings("{}").values
    /*! The themes to choose from, as ThemeList has them. */
    property var themes: []
    /*! Why something could not be saved, or empty. */
    property string notice
    property PixelGrid pixels: PixelGrid {}

    /*! Some settings, by name, were asked for. */
    signal changed(changes: var)
    /*! The font's button was pressed. */
    signal fontRequested
    signal saved
    signal cancelled

    readonly property real labelWidth: pixels.snap(Theme.fontSize * 8)
    readonly property real amountWidth: pixels.snap(Theme.fontSize * 3.5)
    readonly property real spacing: 12

    implicitHeight: pixels.snap(rows.height) + 36

    component Line: Item {
        property string label
        width: rows.width
        height: panel.pixels.snap(Theme.fontSize + 14)
        Label { y: panel.pixels.snap((parent.height - height) / 2); text: parent.label }
    }

    component SliderRow: Line {
        id: row
        /*! The name of the setting. */
        required property string setting
        property string unit: "px"

        Slider {
            objectName: row.setting
            x: panel.labelWidth
            width: row.width - x - panel.amountWidth - 8
            height: row.height
            label: row.label
            value: panel.values[row.setting]
            from: Look.limits(row.setting).from
            to: Look.limits(row.setting).to
            pixels: panel.pixels
            onMoved: value => panel.changed({ [row.setting]: value })
        }

        Label {
            y: panel.pixels.snap((row.height - height) / 2)
            x: row.width - width
            text: panel.values[row.setting] + " " + row.unit
        }
    }

    Column {
        id: rows
        x: 18
        y: 18
        width: panel.width - 36
        spacing: panel.spacing

        Grid {
            id: swatches
            width: parent.width
            // The themes are read a moment later; their first row has its place already.
            height: Math.max(implicitHeight, panel.pixels.snap(Theme.fontSize + 44))
            columns: Math.max(2, Math.floor((width + columnSpacing) / (Theme.fontSize * 7)))
            columnSpacing: 10
            rowSpacing: 10

            Repeater {
                model: panel.themes.length
                Swatch {
                    required property int index
                    readonly property var theme: panel.themes[index]
                    objectName: "theme-" + theme.id
                    width: panel.pixels.snap((swatches.width + swatches.columnSpacing) / swatches.columns
                        - swatches.columnSpacing - 0.5 / panel.pixels.ratio)
                    name: theme.name
                    desk: theme.desk
                    chosen: theme.id === panel.values.theme
                    pixels: panel.pixels
                    onClicked: panel.changed({ theme: theme.id })
                }
            }
        }

        Line {
            label: qsTr("Mode")
            Row {
                x: panel.labelWidth
                spacing: 10
                Repeater {
                    model: [qsTr("Light"), qsTr("Dark")]
                    Button {
                        required property int index
                        required property string modelData
                        readonly property bool dark: index === 1
                        objectName: dark ? "dark" : "light"
                        text: modelData
                        checked: panel.values.dark === dark
                        pixels: panel.pixels
                        onClicked: panel.changed({ dark: dark })
                    }
                }
            }
        }

        Line {
            label: qsTr("Font")
            Button {
                objectName: "font"
                x: panel.labelWidth
                width: parent.width - x
                text: panel.values.font
                pixels: panel.pixels
                onClicked: panel.fontRequested()
            }
        }

        SliderRow { label: qsTr("Font size"); setting: "fontSize" }
        SliderRow { label: qsTr("Corners"); setting: "corners" }
        SliderRow { label: qsTr("Shadow"); setting: "shadow"; unit: "%" }

        Line {
            label: qsTr("Documents")
            Row {
                x: panel.labelWidth
                spacing: 10
                Repeater {
                    model: 3
                    Button {
                        required property int index
                        objectName: "sheets" + (index + 1)
                        text: index === 0 ? qsTr("1 sheet") : qsTr("%1 sheets").arg(index + 1)
                        checked: panel.values.sheets === index + 1
                        pixels: panel.pixels
                        onClicked: panel.changed({ sheets: index + 1 })
                    }
                }
            }
        }

        Rectangle {
            width: parent.width
            height: panel.pixels.line
            color: Theme.ink
            opacity: 0.25
        }

        SliderRow { label: qsTr("Gap"); setting: "gap" }

        Label {
            objectName: "notice"
            width: parent.width
            visible: text !== ""
            text: panel.notice
            wrapMode: Text.Wrap
        }

        Item {
            width: parent.width
            height: save.height + 4
            Button {
                objectName: "cancel"
                x: save.x - width - 14
                y: 4
                text: qsTr("Cancel")
                pixels: panel.pixels
                onClicked: panel.cancelled()
            }
            Button {
                id: save
                objectName: "save"
                x: parent.width - width - 3
                y: 4
                width: implicitWidth + 16
                text: qsTr("Save")
                primary: true
                pixels: panel.pixels
                onClicked: panel.saved()
            }
        }
    }
}
