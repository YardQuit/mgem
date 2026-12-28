// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*!
    The settings in sections, with a list of the sections. A section shows its pages below one another and is
    scrolled; the list and the buttons at the bottom stay in place. It says what was asked for and shows
    \l values; ControlWindow does the rest.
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
    /*! Whether the level of the microphone is shown. */
    property bool soundShown: false
    // Not while the section is still being put in order, nor when it is only scrolled past.
    readonly property bool meterInView: sounds.visible && isInView(sounds.meter)
    onMeterInViewChanged: if (!meterInView) soundShown = false
    Timer { running: panel.meterInView && !panel.soundShown; interval: 200; onTriggered: panel.soundShown = true }
    /*! The battery and the power profiles, in the form of the properties of Power. */
    property var power: ({})
    /*! Whether the page for the power is shown. */
    readonly property bool powerShown: powers.visible && isInView(powers)
    /*! The reader and the stored fingers, in the form of the properties of Fingers. */
    property var fingers: ({})
    /*! The regions there are, as Regions.known returns them. */
    property var regions: []
    /*! The time zone and where the time comes from, in the form of the properties of TimeDate. */
    property var time: ({})
    /*! Whether the page for the time was shown. */
    readonly property bool timeShown: times.visible
    /*! The programs that look after the computer, as Tools has them. */
    property var tools: []
    /*! Why something could not be saved, or empty. */
    property string notice
    property PixelGrid pixels: PixelGrid {}
    /*! The number of the section that is shown. */
    property int current: 0
    /*! What is scrolled. */
    readonly property alias view: view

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
    /*! Another region is to be chosen from the list. */
    signal regionRequested
    /*! Another time zone is to be chosen from the list. */
    signal zoneRequested
    /*! The time is to come from the network, or no longer. */
    signal automaticAsked(on: bool)
    /*! The clock of the computer is to be set to this, in milliseconds since 1970. */
    signal timeAsked(moment: real)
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

    /*! The sections, each with its pages and the programs, by name, that have a window of their own. */
    readonly property var sections: [
        { title: qsTr("Appearance"), pages: [look, windows], programs: [] },
        { title: qsTr("Keyboard and mouse"), pages: [keyboard, pointer], programs: ["mgem-shortcuts"] },
        { title: qsTr("Devices"), pages: [displays, sounds, powers], programs: [] },
        { title: qsTr("Connections"), pages: [], programs: ["mgem-network", "mgem-bluetooth", "mgem-drives", "gliff"] },
        { title: qsTr("Security"), pages: [prints], programs: ["mgem-firewall", "mgem-ssh", "mgem-users"] },
        { title: qsTr("Region and time"), pages: [places, times, clocks], programs: [] },
        { title: qsTr("About"), pages: [about], programs: [] }
    ]

    // Those of the tools that are in a section.
    function toolsOf(section: var): var {
        return tools.filter(tool => section.programs.includes(tool.program));
    }

    // Whether a page is in the section that is shown.
    function isShown(page: Page): bool {
        return page.offered && (sections?.[current]?.pages.includes(page) ?? false);
    }

    // Whether something of an item in the section that is shown can be seen now.
    function isInView(item: Item): bool {
        const top = Places.topIn(item, view.contentItem);
        return top < view.contentY + view.height && top + item.height > view.contentY;
    }

    // Whether there is anything in a section for this computer.
    function hasParts(section: var): bool {
        return section.pages.some(page => page.offered) || toolsOf(section).length > 0;
    }

    // What the section had can go while it is shown, such as a fingerprint reader.
    readonly property bool vacant: !hasParts(sections[current])
    onVacantChanged: Qt.callLater(leave)
    // Goes to the first section when the one that is shown has nothing left.
    function leave() {
        if (vacant)
            current = 0;
    }

    /*! Scrolls until \a item, a part of the section that is shown, is in view. */
    function reveal(item: Item) {
        const top = Places.topIn(item, view.contentItem), room = 12;
        if (top - room < view.contentY)
            view.contentY = Math.max(0, top - room);
        else if (top + item.height + room > view.contentY + view.height)
            view.contentY = Math.max(0, Math.min(top + item.height + room, view.contentHeight) - view.height);
    }

    // What Tab goes to comes into view. A click is on something that is in view, and nothing is to move under it.
    readonly property Item focused: Window.activeFocusItem
    onFocusedChanged: Qt.callLater(follow)
    // Scrolls to what has the keyboard.
    function follow() {
        let item = focused;
        while (item && item !== place)
            item = item.parent;
        if (item && !press.active)
            reveal(focused);
    }

    onCurrentChanged: view.contentY = 0

    implicitWidth: Theme.fontSize * 50
    implicitHeight: pixels.snap(Theme.fontSize * 36)

    Column {
        id: list
        x: 18
        y: 18
        width: panel.pixels.snap(Theme.fontSize * 12)
        spacing: 8

        Repeater {
            model: panel.sections.length
            Button {
                required property int index
                readonly property var section: panel.sections[index]
                objectName: "section" + index
                visible: panel.hasParts(section)
                width: list.width
                text: section.title
                checked: panel.current === index
                pixels: panel.pixels
                onClicked: panel.current = index
            }
        }
    }

    Flickable {
        id: view
        x: list.x + list.width + 20
        width: panel.width - x
        height: panel.pixels.snap(foot.y - 10)
        contentWidth: width
        contentHeight: place.height + 36
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        onContentHeightChanged: returnToBounds()
        onHeightChanged: returnToBounds()

        PointHandler { id: press; acceptedButtons: Qt.AllButtons }

        Column {
            id: place
            y: 18
            width: view.width - 18
            spacing: panel.pixels.snap(28)

            LookPage {
                id: look
                visible: panel.isShown(look)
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
                visible: panel.isShown(windows)
                width: place.width
                values: panel.values
                colours: panel.colours
                pixels: panel.pixels
                onColourRequested: setting => panel.colourRequested(setting)
                onChanged: changes => panel.changed(changes)
            }

            KeyboardPage {
                id: keyboard
                visible: panel.isShown(keyboard)
                width: place.width
                values: panel.values
                computer: panel.computer
                known: panel.layouts
                onLayoutRequested: panel.layoutRequested()
                pixels: panel.pixels
                onChanged: changes => panel.changed(changes)
            }

            PointerPage {
                id: pointer
                visible: panel.isShown(pointer)
                width: place.width
                values: panel.values
                pixels: panel.pixels
                onChanged: changes => panel.changed(changes)
            }

            DisplaysPage {
                id: displays
                visible: panel.isShown(displays)
                width: place.width
                screens: panel.screens
                problem: panel.screenProblem
                pixels: panel.pixels
                onModeRequested: panel.modeRequested()
                onApplied: text => panel.screensApplied(text)
            }

            SoundPage {
                id: sounds
                visible: panel.isShown(sounds)
                width: place.width
                sound: panel.sound
                pixels: panel.pixels
                onDeviceRequested: kind => panel.deviceRequested(kind)
                onAsked: (id, changes) => panel.soundAsked(id, changes)
            }

            PowerPage {
                id: powers
                visible: panel.isShown(powers)
                width: place.width
                values: panel.values
                power: panel.power
                pixels: panel.pixels
                onChanged: changes => panel.changed(changes)
                onProfileAsked: name => panel.profileAsked(name)
            }

            FingersPage {
                id: prints
                visible: panel.isShown(prints)
                width: place.width
                values: panel.values
                fingers: panel.fingers
                pixels: panel.pixels
                onChanged: changes => panel.changed(changes)
                onAddAsked: finger => panel.fingerAsked(finger)
                onRemoveAsked: finger => panel.fingerRemoved(finger)
            }

            RegionPage {
                id: places
                visible: panel.isShown(places)
                width: place.width
                values: panel.values
                known: panel.regions
                pixels: panel.pixels
                onRegionRequested: panel.regionRequested()
            }

            TimePage {
                id: times
                visible: panel.isShown(times)
                width: place.width
                time: panel.time
                pixels: panel.pixels
                onZoneRequested: panel.zoneRequested()
                onAutomaticAsked: on => panel.automaticAsked(on)
                onTimeAsked: moment => panel.timeAsked(moment)
            }

            ClockPage {
                id: clocks
                visible: panel.isShown(clocks)
                width: place.width
                values: panel.values
                pixels: panel.pixels
                onChanged: changes => panel.changed(changes)
            }

            AboutPage {
                id: about
                visible: panel.isShown(about)
                width: place.width
                facts: panel.facts
                pixels: panel.pixels
            }

            Repeater {
                model: panel.toolsOf(panel.sections[panel.current])
                ToolPart {
                    required property var modelData
                    width: place.width
                    tool: modelData
                    pixels: panel.pixels
                    onAsked: panel.toolAsked(modelData.program)
                }
            }
        }
    }

    Rectangle {
        y: view.height
        width: panel.width
        height: panel.pixels.line
        color: Theme.ink
        opacity: 0.25
    }

    Column {
        id: foot
        x: 18
        y: panel.pixels.snap(panel.height - height - 14)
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
