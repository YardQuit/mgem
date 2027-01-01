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
    /*! The applets of the menu bar, as AppletList has them. */
    property var applets: []
    /*! The programs that run or have run in the background, as SeenPrograms has them. */
    property var background: []
    /*! The themes to choose from, as ThemeList has them. */
    property var themes: []
    /*! What is known of the computer, as SystemFacts has it. */
    property var facts: ({})
    /*! The changing of the computer's name, in the form of the properties of ComputerName. */
    property var naming: ({})
    /*! The keyboard of the computer, as Keyboard.computer returns it. */
    property var computer: Keyboard.computer("", "")
    /*! The layouts there are, as Keyboard.known returns them. */
    property var layouts: []
    /*! The pointing devices, as PointerRules.all returns them. */
    property var pointers: []
    /*! The pointing device whose settings are shown, or undefined. */
    readonly property alias pointer: pointer.device
    /*! Whether the page for the pointer is shown. */
    readonly property bool pointersShown: pointer.visible
    /*! The screen whose number of windows in Strip is shown, or undefined. */
    readonly property alias stripScreen: windows.place
    /*! The screens that have or can have a number of their own, each with its \c name and \c title. */
    readonly property alias stripScreens: windows.places
    /*! Whether Hyprland can do all that the page for the depth of windows offers. */
    property bool depthAble: true
    /*! Whether a setting was changed that Cancel would put back. Without one that button reads "Close". */
    property bool undoable: false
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
    /*! The region of the computer, in the form of the properties of SystemRegion. */
    property var computerRegion: ({})
    /*! The time zone and where the time comes from, in the form of the properties of TimeDate. */
    property var time: ({})
    /*! Whether the page for the time was shown. */
    readonly property bool timeShown: times.visible
    /*! The usual programs, in the form of the properties of DefaultPrograms. */
    property var programs: ({})
    /*! Whether the page for the usual programs is shown. */
    readonly property bool programsShown: usuals.visible
    /*! The programs that start at login, in the form of the properties of LoginPrograms. */
    property var logins: ({})
    /*! Whether the page for them is shown. */
    readonly property bool loginsShown: starts.visible
    /*! What programs may do, in the form of the properties of Permissions, with a \c title for each that is known. */
    property var permissions: ({})
    /*! Whether the page for that is shown. */
    readonly property bool permissionsShown: permits.visible
    /*! The prompt of the terminal, in the form of the properties of TerminalPrompt. */
    property var prompt: ({})
    /*! Whether the page for the prompt is shown. */
    readonly property bool promptShown: prompts.visible
    /*! The programs that look after the computer, as Tools has them. */
    property var tools: []
    /*! Why something could not be saved, or empty. */
    property string notice
    property PixelGrid pixels: PixelGrid {}
    /*! The number of the section that is shown. */
    property int current: 0
    /*! What is scrolled. */
    readonly property Flickable view: finding ? results : turning ? contents : pane
    /*! Whether what a search found is shown in place of the section. */
    readonly property bool finding: finder.text.trim() !== ""
    /*!
        Whether there is no room for the list of the sections beside the one that is shown. A button with the name of
        that one then opens the list in its place.
    */
    readonly property bool narrow: width < Theme.fontSize * 38
    onNarrowChanged: turning = false
    /*! Whether that list is shown. */
    property bool turning: false

    /*! Some settings, by name, were asked for. */
    signal changed(changes: var)
    /*! A font for a \a setting is to be chosen from the list. */
    signal fontRequested(setting: string)
    /*! A colour of one's own is to be chosen for a \a setting. */
    signal colourRequested(setting: string)
    /*! Another layout for the keyboard is to be chosen from the list. */
    signal layoutRequested
    /*! Another pointing device is to be chosen from the list. */
    signal pointerRequested
    /*! Another screen's number of windows in Strip is to be shown, chosen from the list. */
    signal stripScreenRequested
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
    /*! Another region for the whole computer is to be chosen from the list. */
    signal computerRegionRequested
    /*! Another time zone is to be chosen from the list. */
    signal zoneRequested
    /*! The time is to come from the network, or no longer. */
    signal automaticAsked(on: bool)
    /*! The clock of the computer is to be set to this, in milliseconds since 1970. */
    signal timeAsked(moment: real)
    /*! The computer is to have this name. */
    signal nameAsked(name: string)
    /*! The window is wanted in which usual settings are put back. */
    signal usualAsked
    /*! Another usual program for a \a purpose is to be chosen from the list. */
    signal programRequested(purpose: string)
    /*! A program that starts at login is to be switched on or off. */
    signal loginAsked(name: string, on: bool)
    /*! Another program to start at login is to be chosen from the list. */
    signal loginRequested
    /*! A command to start at login is to be typed, for a new one where \a program is null. */
    signal loginCommandRequested(program: var)
    /*! A program that starts at login is to be deleted, which is to be asked about. */
    signal loginDeleteRequested(program: var)
    /*! A \a value is to be kept of a \a kind of permission for the program with this \a id. */
    signal permissionAsked(kind: string, value: string, id: string)
    /*! The prompt is to be loaded in toolboxes too, or no longer. */
    signal toolboxesAsked(on: bool)
    /*! The prompt is to be put on another computer, or taken away from one with \a remove. */
    signal promptComputerAsked(remove: bool)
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

    /*! Gives the keyboard back to the button that a command to start at login was asked for with. */
    function returnToLogins() {
        starts.comeBack();
    }

    /*! Shows the settings of the pointing device with this \a name. */
    function showPointer(name: string) {
        pointer.show(name);
    }

    /*! Shows the number of windows in Strip of the screen with this \a name. */
    function showStripScreen(name: string) {
        windows.show(name);
    }

    /*! Takes the keyboard, for a setting to be searched for. */
    function find() {
        finder.takeFocus();
        finder.select(finder.text.length);
    }

    /*! Shows the section again in place of what was found, or of the list of them. Returns whether one was there. */
    function stopFinding(): bool {
        const was = finding || turning;
        finder.text = "";
        turning = false;
        return was;
    }

    /*! The sections, each with its pages and the programs, by name, that have a window of their own. */
    readonly property var sections: [
        { title: qsTr("Appearance"), pages: [look, fonts, menuBar, windows, depth], programs: ["mgem-layout"] },
        { title: qsTr("Displays"), pages: [displays], programs: [] },
        { title: qsTr("Sound"), pages: [sounds], programs: [] },
        { title: qsTr("Power"), pages: [powers], programs: [] },
        { title: qsTr("Devices"), pages: [keyboard, pointer], programs: ["mgem-shortcuts", "mgem-bluetooth", "mgem-drives"] },
        { title: qsTr("Connections"), pages: [], programs: ["mgem-network", "mgem-vpn", "gliff"] },
        { title: qsTr("Security"), pages: [prints, permits], programs: ["mgem-firewall", "mgem-ssh", "mgem-keys", "mgem-users"] },
        { title: qsTr("Programs"), pages: [usuals, starts, prompts], programs: [] },
        { title: qsTr("Region and time"), pages: [places, times, clocks], programs: [] },
        { title: qsTr("About"), pages: [about], programs: [] }
    ]

    // A page that is called what its section is does not say it a second time.
    Component.onCompleted: {
        for (const section of sections)
            for (const page of section.pages)
                page.named = page.title !== section.title;
    }

    // Those of the tools that are in a section.
    function toolsOf(section: var): var {
        return tools.filter(tool => section.programs.includes(tool.program));
    }

    // Whether a page is in the section that is shown.
    function isShown(page: Page): bool {
        return page.offered && (sections?.[current]?.pages.includes(page) ?? false);
    }

    // What can be searched for in a section, as PickList has items: its pages, their settings and its tools. Each has
    // the item to go to, or the program of the tool, which has an item only while the section is shown.
    function spotsIn(section: var, index: int): var {
        const spots = [];
        for (const page of section.pages.filter(page => page.offered)) {
            const where = page.named ? `${section.title}, ${page.title}` : section.title;
            spots.push({ name: page.title, detail: page.named ? section.title : "", words: page.words,
                section: index, item: page });
            spots.push(...page.spots.map(spot => Object.assign({ detail: where, section: index }, spot)));
            for (const line of page.children) {
                if (line instanceof SettingLine && line.offered && line.fullName !== "")
                    spots.push({ name: line.fullName, detail: where, words: line.words,
                        section: index, item: line });
            }
        }
        for (const tool of toolsOf(section))
            spots.push({ name: tool.name, detail: section.title, words: tool.about,
                section: index, tool: tool.program });
        return spots;
    }

    // All of them, known by their names, since others can come among them while something is searched for.
    readonly property var spots: {
        const all = [];
        if (finding)
            sections.forEach((section, index) => all.push(...spotsIn(section, index)));
        return all.map(spot => Object.assign(spot, { value: `${spot.detail}, ${spot.name}` }));
    }

    // Goes to one of the spots, marks its name for a moment and gives the keyboard to its first button or slider.
    function go(spot: var) {
        stopFinding();
        current = spot.section;
        const item = spot.item
            ?? Array.from(place.children).find(part => part instanceof ToolPart && part.tool.program === spot.tool);
        if (!item)
            return;
        if (sought)
            sought.lit = false;
        spot.prepare?.();
        sought = item;
        sought.lit = true;
        glow.restart();
        place.forceLayout();
        showSought();
        const first = item.nextItemInFocusChain(true);
        let parent = first;
        while (parent && parent !== item)
            parent = parent.parent;
        (parent ? first : pane).forceActiveFocus();
    }

    property Item sought: null
    // Scrolls to what was searched for, with something of what stands above it.
    function showSought() {
        if (!sought)
            return;
        const top = Places.topIn(sought, pane.contentItem);
        pane.contentY = pixels.snap(Math.max(0, Math.min(top - pane.height / 3, pane.contentHeight - pane.height)));
    }
    Timer { id: glow; interval: 2500; onTriggered: if (panel.sought) panel.sought.lit = false }

    // Whether something of an item in the section that is shown can be seen now.
    function isInView(item: Item): bool {
        const top = Places.topIn(item, pane.contentItem);
        return !finding && top < pane.contentY + pane.height && top + item.height > pane.contentY;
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

    /*! Scrolls until \a item, a part of the section that is shown, is in section. */
    function reveal(item: Item) {
        pane.contentY = Places.shownAt(item, pane, 12);
    }

    // What Tab goes to comes into view. A click is on something that is in view, and nothing is to move under it.
    readonly property Item focused: Window.activeFocusItem
    onFocusedChanged: Qt.callLater(follow)
    // Scrolls to what has the keyboard, in the section or in the list of them.
    function follow() {
        if (Places.within(focused, place) && !press.active)
            reveal(focused);
        else if (Places.within(focused, buttons))
            names.contentY = Places.shownAt(focused, names, 0);
    }

    onCurrentChanged: {
        // What was searched for is left behind with its section.
        if (sought)
            sought.lit = false;
        sought = null;
        pane.contentY = 0;
        Qt.callLater(showCurrent);
    }
    // The button of the section that is shown is in view, however it was gone to.
    function showCurrent() {
        const button = sectionButtons.itemAt(current);
        if (button)
            names.contentY = Places.shownAt(button, names, 0);
    }

    // How wide the widest line of choices is, in all sections, so that the window keeps its size.
    readonly property real widest: {
        let most = 0;
        for (const section of sections)
            for (const page of section.pages)
                for (const line of page.children)
                    if (line instanceof SettingChoice)
                        most = Math.max(most, line.needed);
        return most;
    }

    // Room at the right of the lines, where the scroll bar is.
    readonly property int margin: 18

    // Where a section begins beside the list of them.
    readonly property real beside: list.x + sideWidth + 20
    readonly property real sideWidth: pixels.snap(Theme.fontSize * 12)

    /*! The width that all pages can be used in. */
    readonly property real leastWidth: Theme.fontSize * 50
    // The menu bar's boxes stand side by side where the screen has room for that.
    implicitWidth: Math.max(leastWidth, Math.ceil(beside + Math.max(widest, menuBar.wanted) + margin + 6))
    // All sections have room in the list where the screen lets the window be as high as that.
    implicitHeight: pixels.snap(Math.max(Theme.fontSize * 36, list.y + finder.height + list.spacing
        + sections.length * (Theme.fontSize + 14) + (sections.length - 1) * buttons.spacing + 16 + save.height + 4 + 14))

    Column {
        id: list
        x: 18
        y: 18
        width: panel.narrow ? panel.pixels.snap((panel.width - 36 - 10) / 2) : panel.sideWidth
        spacing: 8

        TextBox {
            id: finder
            objectName: "finder"
            width: parent.width
            label: qsTr("Search the settings")
            hint: qsTr("Search")
            pixels: panel.pixels
            onAccepted: results.choose()
            Keys.onDownPressed: if (panel.finding) results.enter()
        }

        // The sections are scrolled where the window cannot be high enough for all.
        Flickable {
            id: names
            objectName: "sections"
            visible: !panel.narrow
            width: parent.width
            height: Math.max(0, Math.min(contentHeight, pane.height - list.y - finder.height - list.spacing))
            contentWidth: width
            // With room for the line under the last button.
            contentHeight: buttons.height + panel.pixels.snap(6)
            acceptedButtons: Qt.NoButton
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            onContentHeightChanged: returnToBounds()
            onHeightChanged: {
                returnToBounds();
                Qt.callLater(panel.showCurrent);
            }

            Column {
                id: buttons
                width: names.width
                spacing: 8

                Repeater {
                    id: sectionButtons
                    model: panel.sections.length
                    Button {
                        required property int index
                        readonly property var section: panel.sections[index]
                        objectName: "section" + index
                        visible: panel.hasParts(section)
                        width: buttons.width
                        text: section.title
                        checked: !panel.finding && panel.current === index
                        pixels: panel.pixels
                        onClicked: {
                            panel.stopFinding();
                            panel.current = index;
                        }
                    }
                }
            }
        }
    }

    Button {
        id: turn
        objectName: "turn"
        x: panel.pixels.snap(panel.width - 18 - width)
        y: panel.pixels.snap(list.y + (finder.height - height) / 2)
        width: list.width
        visible: panel.narrow
        text: panel.sections[panel.current].title
        checked: panel.turning && !panel.finding
        pixels: panel.pixels
        Accessible.name: qsTr("Section: %1").arg(text)
        onClicked: {
            const shown = panel.turning && !panel.finding;
            panel.stopFinding();
            panel.turning = !shown;
            if (panel.turning)
                contents.showCurrent();
        }
    }

    ScrollBar {
        visible: !panel.narrow && most > 0
        x: list.x + list.width + 4
        y: list.y + names.y
        height: names.height
        overlay: true
        flickable: names
        pixels: panel.pixels
    }

    Flickable {
        id: pane
        visible: !panel.finding && !panel.turning
        x: panel.narrow ? list.x : panel.beside
        y: panel.narrow ? panel.pixels.snap(list.y + finder.height + 12) : 0
        width: panel.width - x
        height: panel.pixels.snap(foot.y - 10) - y
        contentWidth: width
        contentHeight: place.height + 36
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        onContentHeightChanged: {
            returnToBounds();
            // A page can get more lines a moment after it is shown.
            if (glow.running)
                Qt.callLater(panel.showSought);
        }
        onHeightChanged: returnToBounds()

        PointHandler { id: press; acceptedButtons: Qt.AllButtons }

        Column {
            id: place
            y: 18
            // On a wide screen a slider or a list as wide as the window would be hard to use, and a text hard to read.
            width: Math.min(pane.width - panel.margin, Math.max(panel.widest, panel.pixels.snap(Theme.fontSize * 46)))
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
                onPicturesRequested: panel.picturesRequested()
            }

            FontsPage {
                id: fonts
                visible: panel.isShown(fonts)
                width: place.width
                values: panel.values
                pixels: panel.pixels
                onFontRequested: setting => panel.fontRequested(setting)
                onChanged: changes => panel.changed(changes)
            }

            BarPage {
                id: menuBar
                visible: panel.isShown(menuBar)
                width: Math.max(place.width, Math.min(wanted, pane.width - panel.margin))
                values: panel.values
                applets: panel.applets
                background: panel.background
                pixels: panel.pixels
                onChanged: changes => panel.changed(changes)
                onClockRequested: panel.go({ section: panel.sections.findIndex(one => one.pages.includes(clocks)),
                    item: clocks })
            }

            WindowsPage {
                id: windows
                visible: panel.isShown(windows)
                width: place.width
                values: panel.values
                colours: panel.colours
                screens: panel.screens
                pixels: panel.pixels
                onColourRequested: setting => panel.colourRequested(setting)
                onScreenRequested: panel.stripScreenRequested()
                onChanged: changes => panel.changed(changes)
            }

            DepthPage {
                id: depth
                visible: panel.isShown(depth)
                width: place.width
                able: panel.depthAble
                values: panel.values
                pixels: panel.pixels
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
                devices: panel.pointers
                onDeviceRequested: panel.pointerRequested()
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

            PermissionsPage {
                id: permits
                visible: panel.isShown(permits)
                width: place.width
                permissions: panel.permissions
                values: panel.values
                pixels: panel.pixels
                onPermissionAsked: (kind, value, id) => panel.permissionAsked(kind, value, id)
            }

            ProgramsPage {
                id: usuals
                visible: panel.isShown(usuals)
                width: place.width
                programs: panel.programs
                pixels: panel.pixels
                onProgramRequested: purpose => panel.programRequested(purpose)
            }

            StartPage {
                id: starts
                visible: panel.isShown(starts)
                width: place.width
                logins: panel.logins
                pixels: panel.pixels
                onLoginAsked: (name, on) => panel.loginAsked(name, on)
                onAddRequested: panel.loginRequested()
                onCommandRequested: program => panel.loginCommandRequested(program)
                onDeleteRequested: program => panel.loginDeleteRequested(program)
            }

            PromptPage {
                id: prompts
                visible: panel.isShown(prompts)
                width: place.width
                values: panel.values
                colours: panel.colours
                prompt: panel.prompt
                pixels: panel.pixels
                onChanged: changes => panel.changed(changes)
                onToolboxesAsked: on => panel.toolboxesAsked(on)
                onComputerAsked: remove => panel.promptComputerAsked(remove)
            }

            RegionPage {
                id: places
                visible: panel.isShown(places)
                width: place.width
                values: panel.values
                known: panel.regions
                computer: panel.computerRegion
                pixels: panel.pixels
                onRegionRequested: panel.regionRequested()
                onComputerRegionRequested: panel.computerRegionRequested()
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
                naming: panel.naming
                onNameAsked: name => panel.nameAsked(name)
                onUsualAsked: panel.usualAsked()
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

    PickList {
        id: results
        objectName: "results"
        x: pane.x
        y: Math.max(pane.y, list.y)
        width: pane.width
        height: pane.y + pane.height - y
        visible: panel.finding
        clip: true
        first: true
        searched: finder.text
        items: Search.found(panel.spots, finder.text)
        pixels: panel.pixels
        onChosen: value => panel.go(panel.spots.find(spot => spot.value === value))
    }

    PickList {
        id: contents
        objectName: "contents"
        x: 0
        y: pane.y
        width: panel.width
        height: pane.height
        visible: panel.turning && !panel.finding
        clip: true
        items: panel.sections.map((section, index) => ({ section: section, name: section.title, value: String(index) }))
            .filter(item => panel.hasParts(item.section))
        current: String(panel.current)
        pixels: panel.pixels
        onChosen: value => {
            panel.turning = false;
            panel.current = Number(value);
            pane.forceActiveFocus();
        }
    }

    Label {
        objectName: "nothing"
        x: pane.x
        y: results.y + 8
        visible: panel.finding && results.items.length === 0
        text: qsTr("No setting is called that.")
    }

    Rectangle {
        y: pane.y + pane.height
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
                text: panel.undoable ? qsTr("Cancel") : qsTr("Close")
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
