// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*! Which window has the keyboard, and how windows stand and are framed. */
Page {
    id: page

    /*! The colours of the theme in use, as Look.theme returns them. */
    property var colours: Look.theme("{}", false).values

    /*! Returns the choices for \a setting, the colour of a frame. The first is the theme's and has the name \a usual. */
    function frameColours(setting: string, usual: string): var {
        return [
            { name: usual, value: "theme" }, { name: qsTr("Ink"), value: "ink" }, { name: qsTr("Blue"), value: "#2f6bff" },
            { name: qsTr("Red"), value: "#d6336c" }, { name: qsTr("Yellow"), value: "#f2b705" }
        ].map(choice => Object.assign(choice, { colour: Look.colourOf(setting, choice.value, page.colours) }))
    }

    /*! The connected screens, as ScreenRules.connected returns them. */
    property var screens: []
    /*! Those, and the ones with a number of their own that are not connected, each with its \c name and \c title. */
    readonly property var places: screens.concat(values.stripScreens
        .filter(own => !screens.some(screen => screen.name === own.name))
        .map(own => ({ name: own.name, title: own.name, away: true })))
    /*! The screen whose number is shown, or undefined when none is known. */
    property var place
    // It is held on to, so that one that is plugged in does not take its place.
    onPlacesChanged: show(place?.name ?? "")

    /*! Shows the number of the screen with this \a name, or else of the first that has its own. */
    function show(name: string) {
        place = places.find(screen => screen.name === name)
            ?? places.find(screen => values.stripScreens.some(own => own.name === screen.name)) ?? places[0];
    }

    /*! Another screen is to be chosen from the list. */
    signal screenRequested

    // With one screen and no number of its own anywhere there is nothing to choose between.
    readonly property bool apart: places.length > 1 || values.stripScreens.length > 0

    // The number of the screen: its own, or else the one for all.
    QtObject {
        id: own
        readonly property var kept: page.values.stripScreens.find(one => one.name === page.place?.name)
        readonly property var values: ({ stripWindows: kept?.windows ?? page.values.stripWindows })

        signal changed(changes: var)
        onChanged: changes => keep([changes.stripWindows])

        // Puts a number, or none, in the place of what the screen has.
        function keep(numbers: var) {
            const name = page.place.name;
            page.changed({ stripScreens: page.values.stripScreens.filter(one => one.name !== name)
                .concat(numbers.map(windows => ({ name: name, windows: windows }))) });
        }
    }

    title: qsTr("Windows")

    SettingChoice {
        page: page
        label: qsTr("Focus")
        words: qsTr("active hover mouse follow click")
        setting: "clickFocus"
        choices: [{ name: qsTr("By a click"), value: true }, { name: qsTr("Under the pointer"), value: false }]
    }

    SettingSlider {
        page: page
        label: qsTr("Dim the others")
        words: qsTr("inactive darker")
        setting: "dimOthers"
        unit: "%"
        zero: qsTr("Off")
    }
    SettingSlider { page: page; label: qsTr("Gap"); words: qsTr("space distance margin tiling"); setting: "gap" }

    SettingSlider {
        page: page
        label: qsTr("Side by side in Strip")
        fullName: qsTr("Windows side by side in Strip")
        words: qsTr("strip columns width share equal number")
        setting: "stripWindows"
        unit: ""
    }
    SettingLine {
        page: page
        offered: page.apart
        label: qsTr("For screen")
        fullName: qsTr("Strip on one screen")
        words: qsTr("monitor side by side own number")
        Button {
            objectName: "stripScreen"
            width: parent.width - 4
            text: page.place?.title ?? ""
            pixels: page.pixels
            onClicked: page.screenRequested()
        }
    }
    Label {
        objectName: "stripScreenAway"
        width: page.width
        visible: page.apart && page.place?.away === true
        text: qsTr("It is not connected. Its number is kept.")
        wrapMode: Text.Wrap
    }
    SettingLine {
        page: page
        offered: page.apart
        label: qsTr("Its number")
        fullName: qsTr("Number of windows for one screen")
        words: qsTr("strip monitor side by side")
        Repeater {
            model: [{ name: qsTr("That for all"), value: false }, { name: qsTr("Its own"), value: true }]
            Button {
                required property var modelData
                objectName: "stripOwn-" + modelData.value
                text: modelData.name
                checked: !!own.kept === modelData.value
                pixels: page.pixels
                onClicked: own.keep(modelData.value ? [own.values.stripWindows] : [])
            }
        }
    }
    SettingSlider {
        objectName: "stripOwnLine"
        offered: page.apart && !!own.kept
        page: page
        source: own
        label: qsTr("On this screen")
        fullName: qsTr("Windows side by side on one screen")
        words: qsTr("strip monitor")
        setting: "stripWindows"
        unit: ""
    }

    SettingLine {
        page: page
        label: qsTr("Title bars")
        words: qsTr("strip grid decoration")
        Repeater {
            model: [{ name: qsTr("Strip"), setting: "stripTitles" }, { name: qsTr("Grid"), setting: "gridTitles" }]
            Button {
                required property var modelData
                objectName: modelData.setting
                text: modelData.name
                checked: page.values[modelData.setting]
                pixels: page.pixels
                onClicked: page.changed({ [modelData.setting]: !checked })
            }
        }
    }

    // In Desktop, and of dialogs everywhere.
    SettingTitle {
        page: page
        label: qsTr("Active title")
        fullName: qsTr("Active window's title")
        words: qsTr("window title bar style pattern lines dialogs")
        setting: "titleStyle"
    }

    SettingTitle {
        page: page
        label: qsTr("Strip and Grid")
        fullName: qsTr("Active window's title in Strip and Grid")
        words: qsTr("window title bar style pattern lines tiling")
        setting: "tiledTitleStyle"
        offered: page.values.stripTitles || page.values.gridTitles
    }

    // In Firefox and Ladybird, from their next start.
    SettingChoice {
        page: page
        label: qsTr("Browsers' title")
        words: qsTr("firefox ladybird title bar")
        setting: "browserTitle"
        choices: [{ name: qsTr("Its own"), value: false }, { name: qsTr("MGEM's"), value: true }]
    }

    // In Ladybird, from its next start.
    SettingChoice {
        page: page
        label: qsTr("Browsers' colours")
        words: qsTr("ladybird theme colors")
        setting: "browserColours"
        choices: [{ name: qsTr("Its own"), value: false }, { name: qsTr("MGEM's"), value: true }]
    }

    // In programs with a title bar of their own, from their next start.
    SettingChoice {
        page: page
        label: qsTr("Own buttons")
        fullName: qsTr("Programs' own buttons")
        words: qsTr("close box title bar minimize")
        setting: "ownClose"
        choices: [{ name: qsTr("Close"), value: true }, { name: qsTr("None"), value: false }]
    }

    // Around the active window where there are no title bars.
    SettingChoice { page: page; label: qsTr("Active frame"); words: qsTr("border focus"); setting: "activeFrame" }

    SettingColour {
        page: page
        label: qsTr("Its colour")
        fullName: qsTr("Active frame's colour")
        words: qsTr("border accent")
        setting: "frameColour"
        choices: page.frameColours("frameColour", qsTr("The theme's colour"))
    }

    SettingSlider {
        page: page
        label: qsTr("Its width")
        fullName: qsTr("Active frame's width")
        words: qsTr("border thickness")
        setting: "frameWidth"
    }

    // These are as wide, so that nothing moves when the focus does. None leaves the room for one.
    SettingColour {
        page: page
        label: qsTr("Other frames")
        fullName: qsTr("Other frames' colour")
        words: qsTr("border inactive hide width")
        setting: "otherFrames"
        choices: page.frameColours("otherFrames", qsTr("The theme's grey"))
            .concat({ name: qsTr("None"), value: "none", colour: "transparent" })
    }

    // With one window left, and as a place that is remembered when that closes.
    SettingChoice { page: page; label: qsTr("Stacks stay"); words: qsTr("tabs group keep remember empty last"); setting: "stacksStay" }

    // The title that the windows of a stack share.
    SettingColour {
        page: page
        label: qsTr("Stacks: window in front")
        words: qsTr("tabs group title colour active")
        setting: "stackActive"
        choices: page.frameColours("stackActive", qsTr("The theme's colour"))
    }

    SettingColour {
        page: page
        label: qsTr("Stacks: other windows")
        words: qsTr("tabs group title colour inactive")
        setting: "stackOther"
        choices: page.frameColours("stackOther", qsTr("The theme's colour"))
    }
}
