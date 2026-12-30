// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! A line with a picture under its name for each style that the title of the active window can have. */
SettingLine {
    id: line

    /*! The name of the setting. */
    required property string setting

    readonly property var names: ({
        lines: qsTr("Lines"), fine: qsTr("Fine lines"), bars: qsTr("Bars"), double: qsTr("Two lines"),
        slanted: qsTr("Slanted"), crossed: qsTr("Crossed"), dots: qsTr("Dots"), bricks: qsTr("Bricks"),
        coloured: qsTr("Coloured"), ink: qsTr("Ink"), accent: qsTr("Accent"), plain: qsTr("Plain")
    })

    height: pictures.y + pictures.height

    Grid {
        id: pictures
        // Under the name and not beside it, where the pictures would be too narrow for a pattern.
        parent: line
        y: line.page.lineHeight
        width: line.width
        columns: 3
        columnSpacing: line.page.pixels.snap(6)
        rowSpacing: line.page.pixels.snap(4)

        Repeater {
            model: Titles.names()
            TitlePicture {
                required property string modelData
                objectName: line.setting + "-" + modelData
                width: line.page.pixels.snap((pictures.width + pictures.columnSpacing) / pictures.columns
                    - pictures.columnSpacing - 0.5 / line.page.pixels.ratio)
                style: modelData
                name: line.names[modelData]
                purpose: line.fullName
                chosen: line.source.values[line.setting] === modelData
                pixels: line.page.pixels
                onClicked: line.source.changed({ [line.setting]: modelData })
            }
        }
    }
}
