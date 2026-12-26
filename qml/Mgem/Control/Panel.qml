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
    /*! The colours of the theme in use, as Look.theme returns them. */
    property var colours: Look.theme("{}", false).values
    /*! The themes to choose from, as ThemeList has them. */
    property var themes: []
    /*! Why something could not be saved, or empty. */
    property string notice
    property PixelGrid pixels: PixelGrid {}

    /*! Some settings, by name, were asked for. */
    signal changed(changes: var)
    /*! The font's button was pressed. */
    signal fontRequested
    /*! A folder with pictures is to be shown, to choose a wallpaper from. */
    signal picturesRequested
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
            label: qsTr("Wallpaper")
            Row {
                x: panel.labelWidth
                spacing: 10
                Button {
                    objectName: "wallpaper"
                    text: qsTr("Choose...")
                    pixels: panel.pixels
                    onClicked: panel.picturesRequested()
                }
                Button {
                    objectName: "noWallpaper"
                    text: qsTr("None")
                    checked: panel.values.wallpaper === ""
                    pixels: panel.pixels
                    onClicked: panel.changed({ wallpaper: "" })
                }
            }
        }

        Line {
            label: qsTr("Its colours")
            Row {
                x: panel.labelWidth
                spacing: 10
                Repeater {
                    model: [qsTr("Its own"), qsTr("The theme's")]
                    Button {
                        required property int index
                        required property string modelData
                        readonly property bool toned: index === 1
                        objectName: toned ? "toned" : "ownColours"
                        text: modelData
                        checked: panel.values.wallpaperToned === toned
                        pixels: panel.pixels
                        onClicked: panel.changed({ wallpaperToned: toned })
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

        Line {
            label: qsTr("Title bars")
            Row {
                x: panel.labelWidth
                spacing: 10
                Repeater {
                    model: [
                        { name: qsTr("Strip"), setting: "stripTitles" },
                        { name: qsTr("Grid"), setting: "gridTitles" }
                    ]
                    Button {
                        required property var modelData
                        objectName: modelData.setting
                        text: modelData.name
                        checked: panel.values[modelData.setting]
                        pixels: panel.pixels
                        onClicked: panel.changed({ [modelData.setting]: !checked })
                    }
                }
            }
        }

        // Around the active window where there are no title bars.
        Line {
            label: qsTr("Active frame")
            Row {
                x: panel.labelWidth
                spacing: 10
                Button {
                    objectName: "activeFrame"
                    text: checked ? qsTr("On") : qsTr("Off")
                    checked: panel.values.activeFrame
                    pixels: panel.pixels
                    onClicked: panel.changed({ activeFrame: !checked })
                }
                Repeater {
                    model: [
                        { name: qsTr("The theme's colour"), value: "theme" }, { name: qsTr("Ink"), value: "ink" },
                        { name: qsTr("Blue"), value: "#2f6bff" }, { name: qsTr("Red"), value: "#d6336c" },
                        { name: qsTr("Yellow"), value: "#f2b705" }
                    ]
                    Dot {
                        required property var modelData
                        objectName: "frame-" + modelData.value
                        name: modelData.name
                        colour: Look.frameColourOf(modelData.value, panel.colours)
                        chosen: panel.values.frameColour === modelData.value
                        pixels: panel.pixels
                        onClicked: panel.changed({ frameColour: modelData.value })
                    }
                }
            }
        }

        SliderRow { label: qsTr("Frame width"); setting: "frameWidth" }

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
