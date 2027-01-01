// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! The theme, the wallpaper and the shape of things. */
Page {
    id: page

    /*! The themes to choose from, as ThemeList has them. */
    property var themes: []

    /*! A folder with pictures is to be shown, to choose a wallpaper from. */
    signal picturesRequested

    title: qsTr("Look")
    words: qsTr("theme colours style")

    Grid {
        id: swatches
        width: parent.width
        // The themes are read a moment later; their first row has its place already.
        height: Math.max(implicitHeight, page.pixels.snap(Theme.fontSize + 44))
        columns: Math.max(2, Math.floor((width + columnSpacing) / (Theme.fontSize * 7)))
        columnSpacing: 10
        rowSpacing: 10

        Repeater {
            model: page.themes.length
            Swatch {
                required property int index
                readonly property var theme: page.themes[index]
                objectName: "theme-" + theme.id
                width: page.pixels.snap((swatches.width + swatches.columnSpacing) / swatches.columns
                    - swatches.columnSpacing - 0.5 / page.pixels.ratio)
                name: theme.name
                desk: theme.desk
                chosen: theme.id === page.values.theme
                pixels: page.pixels
                onClicked: page.changed({ theme: theme.id })
            }
        }
    }

    SettingColour {
        page: page
        label: qsTr("Accent colour")
        words: qsTr("highlight")
        setting: "accentColour"
        choices: [
            { name: qsTr("The theme's colour"), value: "theme",
                colour: page.themes.find(theme => theme.id === page.values.theme)?.accent ?? Theme.accent },
            { name: qsTr("Blue"), value: "#2f6bff", colour: "#2f6bff" },
            { name: qsTr("Purple"), value: "#8e5cd9", colour: "#8e5cd9" },
            { name: qsTr("Red"), value: "#d6336c", colour: "#d6336c" },
            { name: qsTr("Orange"), value: "#e8730c", colour: "#e8730c" },
            { name: qsTr("Yellow"), value: "#f2b705", colour: "#f2b705" }
        ]
    }

    SettingChoice {
        page: page
        label: qsTr("Mode")
        words: qsTr("dark light night")
        setting: "dark"
        choices: [{ name: qsTr("Light"), value: false }, { name: qsTr("Dark"), value: true }]
    }

    SettingColour {
        page: page
        label: qsTr("Desk colour")
        words: qsTr("background desktop")
        setting: "deskColour"
        choices: [{ name: qsTr("The theme's colour"), value: "theme",
            colour: page.themes.find(theme => theme.id === page.values.theme)?.desk ?? Theme.accent }]
    }

    SettingChoice {
        page: page
        label: qsTr("My colours at the login screen")
        words: qsTr("greeter sign in theme dark")
        setting: "loginColours"
    }

    SettingLine {
        page: page
        label: qsTr("Wallpaper")
        words: qsTr("background picture image")
        Button {
            objectName: "wallpaper"
            text: qsTr("Choose...")
            pixels: page.pixels
            onClicked: page.picturesRequested()
        }
        Button {
            objectName: "noWallpaper"
            text: qsTr("None")
            checked: page.values.wallpaper === ""
            pixels: page.pixels
            onClicked: page.changed({ wallpaper: "" })
        }
    }

    SettingChoice {
        page: page
        label: qsTr("Its colours")
        fullName: qsTr("Wallpaper's colours")
        words: qsTr("background tint")
        setting: "wallpaperToned"
        choices: [{ name: qsTr("Its own"), value: false }, { name: qsTr("The theme's"), value: true }]
    }

    SettingSlider {
        page: page
        label: qsTr("Icon size")
        words: qsTr("bigger smaller")
        setting: "iconSize"
        step: 8
    }
    SettingSlider { page: page; label: qsTr("Corners"); words: qsTr("round radius border"); setting: "corners" }

    SettingChoice {
        page: page
        label: qsTr("Documents")
        words: qsTr("icons paper files")
        setting: "sheets"
        choices: [{ name: qsTr("1 sheet"), value: 1 }, { name: qsTr("2 sheets"), value: 2 },
            { name: qsTr("3 sheets"), value: 3 }]
    }
}
