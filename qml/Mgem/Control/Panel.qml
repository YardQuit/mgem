// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*!
    The settings on their pages, with a list of the pages. It says what was asked for
    and shows \l values; ControlWindow does the rest.
*/
Item {
    id: panel

    /*! The settings, as Look.settings returns them. */
    property var values: Look.settings("{}").values
    /*! The colours of the theme in use, as Look.theme returns them. */
    property var colours: Look.theme("{}", false).values
    /*! The themes to choose from, as ThemeList has them. */
    property var themes: []
    /*! What is known of the computer, as SystemFacts has it. */
    property var facts: ({})
    /*! The keyboard of the computer, as Keyboard.computer returns it. */
    property var computer: Keyboard.computer("", "")
    /*! The layouts there are, as Keyboard.known returns them. */
    property var layouts: []
    /*! The connected screens, as ScreenRules.connected returns them. */
    property var screens: []
    /*! Why the screens were not changed, or empty. */
    property string screenProblem
    /*! The screen that is chosen on the page for them, or null. */
    readonly property alias screen: displays.screen
    /*! The devices and programs with sound, in the form of the properties of Sound. */
    property var sound: ({})
    /*! Whether the page for the sound is shown. */
    readonly property alias soundShown: sounds.visible
    /*! The battery and the power profiles, in the form of the properties of Power. */
    property var power: ({})
    /*! Whether the page for the power is shown. */
    readonly property alias powerShown: powers.visible
    /*! The reader and the stored fingers, in the form of the properties of Fingers. */
    property var fingers: ({})
    /*! The programs that look after the computer, as Tools has them. */
    property var tools: []
    /*! Why something could not be saved, or empty. */
    property string notice
    property PixelGrid pixels: PixelGrid {}
    /*! The number of the page that is shown. */
    property int current: 0

    /*! Some settings, by name, were asked for. */
    signal changed(changes: var)
    /*! The font's button was pressed. */
    signal fontRequested
    /*! A colour of one's own is to be chosen for a \a setting. */
    signal colourRequested(setting: string)
    /*! Another layout for the keyboard is to be chosen from the list. */
    signal layoutRequested
    /*! A folder with pictures is to be shown, to choose a wallpaper from. */
    signal picturesRequested
    /*! Another resolution for \l screen is to be chosen from the list. */
    signal modeRequested
    /*! The screens are to be tried like this, in the form of screens.json. */
    signal screensApplied(text: string)
    /*! Another device is to be chosen from the list, for "output" or "input". */
    signal deviceRequested(kind: string)
    /*! The \c volume or \c muted of the device or program with this \a id was asked for. */
    signal soundAsked(id: int, changes: var)
    /*! Another power profile was asked for. */
    signal profileAsked(name: string)
    /*! A finger is to be added, or, when it is empty, adding is to stop. */
    signal fingerAsked(finger: string)
    /*! A stored finger is to be removed. */
    signal fingerRemoved(finger: string)
    /*! One of \l tools is to be opened. */
    signal toolAsked(program: string)
    signal saved
    signal cancelled

    /*! Changes the resolution of \l screen, on the page. */
    function setMode(mode: string) {
        displays.setMode(mode);
    }

    readonly property var pages: [look, windows, pointer, keyboard, displays, sounds, powers, prints, about]
    readonly property real pagesHeight: Math.max(list.height, ...pages.filter(page => page.offered).map(page => page.implicitHeight))

    implicitHeight: pixels.snap(place.y + place.height + 14 + foot.height) + 18

    component PageButton: Button {
        required property int index
        objectName: "page" + index
        visible: panel.pages[index].offered
        width: list.width
        text: panel.pages[index].title
        checked: panel.current === index
        pixels: panel.pixels
        onClicked: panel.current = index
    }

    Column {
        id: list
        x: 18
        y: 18
        width: panel.pixels.snap(Theme.fontSize * 8)
        spacing: 8

        Repeater {
            model: panel.pages.length - 1
            PageButton {}
        }
        // These are windows of their own.
        Repeater {
            model: panel.tools
            Button {
                required property var modelData
                objectName: modelData.program
                width: list.width
                text: modelData.name + "..."
                pixels: panel.pixels
                onClicked: panel.toolAsked(modelData.program)
            }
        }
        // About is always the last.
        PageButton { index: panel.pages.length - 1 }
    }

    Item {
        id: place
        x: list.x + list.width + 20
        y: 18
        width: panel.width - x - 18
        height: panel.pixels.snap(panel.pagesHeight)

        LookPage {
            id: look
            visible: panel.current === 0
            width: place.width
            values: panel.values
            themes: panel.themes
            pixels: panel.pixels
            onColourRequested: setting => panel.colourRequested(setting)
            onChanged: changes => panel.changed(changes)
            onFontRequested: panel.fontRequested()
            onPicturesRequested: panel.picturesRequested()
        }

        WindowsPage {
            id: windows
            visible: panel.current === 1
            width: place.width
            values: panel.values
            colours: panel.colours
            pixels: panel.pixels
            onColourRequested: setting => panel.colourRequested(setting)
            onChanged: changes => panel.changed(changes)
        }

        PointerPage {
            id: pointer
            visible: panel.current === 2
            width: place.width
            values: panel.values
            pixels: panel.pixels
            onChanged: changes => panel.changed(changes)
        }

        KeyboardPage {
            id: keyboard
            visible: panel.current === 3
            width: place.width
            values: panel.values
            computer: panel.computer
            known: panel.layouts
            onLayoutRequested: panel.layoutRequested()
            pixels: panel.pixels
            onChanged: changes => panel.changed(changes)
        }

        DisplaysPage {
            id: displays
            visible: panel.current === 4
            width: place.width
            screens: panel.screens
            problem: panel.screenProblem
            pixels: panel.pixels
            onModeRequested: panel.modeRequested()
            onApplied: text => panel.screensApplied(text)
        }

        SoundPage {
            id: sounds
            visible: panel.current === 5
            width: place.width
            sound: panel.sound
            pixels: panel.pixels
            onDeviceRequested: kind => panel.deviceRequested(kind)
            onAsked: (id, changes) => panel.soundAsked(id, changes)
        }

        PowerPage {
            id: powers
            visible: panel.current === 6
            width: place.width
            values: panel.values
            power: panel.power
            pixels: panel.pixels
            onChanged: changes => panel.changed(changes)
            onProfileAsked: name => panel.profileAsked(name)
        }

        FingersPage {
            id: prints
            visible: panel.current === 7
            width: place.width
            values: panel.values
            fingers: panel.fingers
            pixels: panel.pixels
            onChanged: changes => panel.changed(changes)
            onAddAsked: finger => panel.fingerAsked(finger)
            onRemoveAsked: finger => panel.fingerRemoved(finger)
        }

        AboutPage {
            id: about
            visible: panel.current === 8
            width: place.width
            facts: panel.facts
            pixels: panel.pixels
        }
    }

    Column {
        id: foot
        x: 18
        // In a larger window the buttons stay at the bottom.
        y: panel.pixels.snap(Math.max(place.y + place.height + 14, panel.height - height - 18))
        width: panel.width - 36
        spacing: 12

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
