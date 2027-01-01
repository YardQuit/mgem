// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Background
import Mgem.Fingers
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Permissions
import Mgem.Picker
import Mgem.Power
import Mgem.Programs
import Mgem.Region
import Mgem.Settings
import Mgem.Shell
import Mgem.Sound
import Mgem.System
import Mgem.Toolkit

/*!
    The Control Panel. A change is saved at once, so that the whole desktop shows
    it. Save keeps it and the window stays; Cancel and the close box put back what was there before. The
    screens, the sound, the power profile, the region and the name of the computer, the time, the usual programs, the
    prompt in toolboxes, what programs may do and the fingers are not among the settings and stay as they were made.
*/
SmallWindow {
    id: win

    required property Settings settings

    /*! The window is done with. */
    signal finished

    /*! The settings file as it was when the window opened, or when Save was last pressed. */
    property string before: ""
    /*! What was asked for and is not saved yet. */
    property var waiting: ({})
    /*! Why the last change could not be saved, or empty. */
    property string problem: ""
    /*!
        What is being chosen in place of the pages: "font", "layout", "mode", "output", "input", "pointer", "stripScreen",
        "program", "login", "zone", "region" or "computerRegion" from a list, or the "colour" for the setting
        \l colouring, "promptPut" or "promptRemove" for a computer and the prompt, "command" for one to start at
        login, or empty.
    */
    property string choosing: ""
    property string colouring: "frameColour"
    /*! The setting that a font is being chosen for. */
    property string fontSetting: "font"
    /*! What a usual program is being chosen for. */
    property string purpose: "terminal"
    /*! The names of the fonts that have one width for every letter. */
    property var fixedFamilies: []
    readonly property var fonts: {
        // Terminals and the like cannot do with any other.
        const fixed = ["terminalFont", "fixedFont"].includes(fontSetting);
        const found = Qt.fontFamilies().filter(name => !fixed || fixedFamilies.includes(name))
            .map(name => ({ name: name, value: name, family: name }));
        const unset = fontSetting === "documentFont" ? qsTr("The computer's own") : qsTr("As the system");
        return fontSetting === "font" ? found : [{ name: unset, value: "" }].concat(found);
    }
    readonly property var modes: [{ name: qsTr("Automatic"), value: "preferred" }]
        .concat((panel.screen?.modes ?? []).map(mode => ({ name: ScreenRules.modeName(mode), value: mode })))
    readonly property bool choosingDevice: choosing === "output" || choosing === "input"
    readonly property var layouts: Keyboard.known(rules.text())
    /*! Whether the list is a long one that is searched. */
    readonly property bool searching: ["login", "zone", "region", "computerRegion"].includes(choosing)
    /*! What such a list has. */
    readonly property var searched: choosing === "login" ? logins.others : choosing === "zone" ? time.zones
        : choosing === "region" ? Regions.forAccount(regions, computerRegion.region)
        : Regions.forComputer(regions)
    /*! The regions there are, as Regions.known returns them. */
    property var regions: []

    readonly property bool reaching: choosing === "promptPut" || choosing === "promptRemove"
    readonly property bool typingCommand: choosing === "command"
    /*! The program whose command is being changed, or null for a new command. */
    property var changing: null

    function typeCommand(program: var) {
        changing = program;
        logins.trouble = "";
        choose("command");
    }

    function endCommand() {
        choosing = "";
        panel.returnToLogins();
    }

    function choose(what: string) {
        choosing = what;
        finder.text = "";
        if (reaching || typingCommand)
            return;
        if (what === "colour") {
            colours.takeFocus();
            return;
        }
        picker.showCurrent();
        if (searching)
            finder.takeFocus();
    }

    function pick(value: string) {
        if (choosing === "font") {
            change({ [fontSetting]: value });
            return;
        }
        if (choosing === "mode") {
            panel.setMode(value);
            choosing = "";
            return;
        }
        if (choosing === "pointer") {
            panel.showPointer(value);
            choosing = "";
            return;
        }
        if (choosing === "stripScreen") {
            panel.showStripScreen(value);
            choosing = "";
            return;
        }
        if (choosing === "program") {
            defaults.set(purpose, value);
            choosing = "";
            return;
        }
        if (choosing === "login") {
            logins.add(value);
            choosing = "";
            return;
        }
        if (choosing === "zone") {
            time.setZone(value);
            choosing = "";
            return;
        }
        if (choosing === "region") {
            change({ region: value });
            choosing = "";
            return;
        }
        if (choosing === "computerRegion") {
            computerRegion.set(value);
            choosing = "";
            return;
        }
        if (choosingDevice) {
            sound.use(Number(value));
            choosing = "";
            return;
        }
        const layouts = Keyboard.inUse(panel.values, computer.keyboard).layouts;
        if (!layouts.includes(value))
            change({ layouts: layouts.concat(value).join(",") });
        choosing = "";
    }

    // The names of the settings that were changed here since then.
    property var changed: []

    function change(changes: var) {
        changed = changed.concat(Object.keys(changes).filter(name => !changed.includes(name)));
        waiting = Object.assign({}, waiting, changes);
        if (!pace.running)
            pace.start();
    }

    function write() {
        pace.stop();
        if (Object.keys(waiting).length === 0)
            return;
        problem = settings.save(waiting);
        waiting = {};
    }

    // From here on nothing is taken back that was changed earlier.
    function begin() {
        before = settings.snapshot();
        changed = [];
    }

    function keep() {
        write();
        // A file with a mistake in it takes nothing; the panel says so.
        if (problem === "")
            begin();
    }

    function leave() {
        pace.stop();
        settings.restore(before, changed);
        begin();
        finished();
    }

    function back() {
        if (reaching && reach.item)
            reach.item.back();
        else if (typingCommand)
            endCommand();
        else if (choosing !== "")
            choosing = "";
        else if (!panel.stopFinding())
            leave();
    }

    title: choosing === "font" ? qsTr("Control Panel/Font/")
        : choosing === "colour" ? qsTr("Control Panel/Colour/")
        : choosing === "layout" ? qsTr("Control Panel/Layout/")
        : choosing === "mode" ? qsTr("Control Panel/Resolution/")
        : choosing === "output" ? qsTr("Control Panel/Output/")
        : choosing === "pointer" ? qsTr("Control Panel/Pointing device/")
        : choosing === "stripScreen" ? qsTr("Control Panel/Screen/")
        : choosing === "program" ? qsTr("Control Panel/Default program/")
        : choosing === "login" || typingCommand ? qsTr("Control Panel/Start at login/")
        : choosing === "region" ? qsTr("Control Panel/Region/")
        : choosing === "computerRegion" ? qsTr("Control Panel/Region of the computer/")
        : choosing === "zone" ? qsTr("Control Panel/Time zone/")
        : reaching ? qsTr("Control Panel/Prompt on a computer/")
        : choosing === "input" ? qsTr("Control Panel/Input/") : qsTr("Control Panel")
    flickable: choosing === "colour" ? colourPage : reaching ? reach.item?.shown ?? null
        : typingCommand ? commandBox.item
        : choosing !== "" ? picker : panel.view
    implicitWidth: Math.min(panel.implicitWidth, room.width)
    implicitHeight: Math.min(panel.implicitHeight + Theme.fontSize + 16, room.height)
    least: Qt.size(Math.min(panel.leastWidth, implicitWidth), implicitHeight)
    onCloseRequested: entirely => entirely ? leave() : back()
    onClosed: leave()

    Component.onCompleted: {
        before = settings.snapshot();
        panel.depthAble = modes.can("depth");
        panel.find();
    }

    // A slider asks for more changes than need saving.
    Timer { id: pace; interval: 80; onTriggered: win.write() }

    Shortcut { sequences: [StandardKey.Close]; onActivated: win.leave() }
    Shortcut { sequences: [StandardKey.Cancel]; onActivated: win.back() }
    Shortcut { sequences: [StandardKey.Find]; enabled: win.choosing === ""; onActivated: panel.find() }

    Panel {
        id: panel
        anchors.fill: parent
        visible: win.choosing === ""
        undoable: win.changed.length > 0
        values: Object.assign({}, win.settings.values, win.waiting)
        colours: win.settings.colours
        themes: list.items
        applets: barApplets.found
        background: backgroundPrograms.programs
        facts: system.facts
        naming: naming
        onNameAsked: name => naming.set(name)
        onUsualAsked: Quickshell.execDetached(["mgem-control", "--usual"])
        computer: computer.keyboard
        layouts: win.layouts
        notice: win.problem
        pixels: win.pixels
        onChanged: changes => win.change(changes)
        onFontRequested: setting => {
            win.fontSetting = setting;
            win.choose("font");
        }
        onColourRequested: setting => {
            win.colouring = setting;
            win.choose("colour");
        }
        onLayoutRequested: win.choose("layout")
        pointers: pointers.devices
        onPointerRequested: win.choose("pointer")
        onStripScreenRequested: win.choose("stripScreen")
        screens: screenList.screens
        sound: sound
        power: power
        fingers: fingers
        time: time
        regions: win.regions
        computerRegion: computerRegion
        onRegionRequested: win.choose("region")
        onComputerRegionRequested: win.choose("computerRegion")
        onZoneRequested: win.choose("zone")
        onAutomaticAsked: on => time.setAutomatic(on)
        onTimeAsked: moment => time.setTime(moment)
        onModeRequested: win.choose("mode")
        onDeviceRequested: kind => win.choose(kind)
        onSoundAsked: (id, changes) => sound.change(id, changes)
        onProfileAsked: name => power.use(name)
        onFingerAsked: finger => finger === "" ? fingers.stop() : fingers.add(finger)
        onFingerRemoved: finger => fingers.remove(finger)
        programs: defaults
        onProgramRequested: purpose => {
            win.purpose = purpose;
            win.choose("program");
        }
        logins: logins
        onLoginAsked: (name, on) => logins.set(name, on)
        onLoginRequested: win.choose("login")
        onLoginCommandRequested: program => win.typeCommand(program)
        onLoginDeleteRequested: program => {
            deleting.program = program;
            deleting.visible = true;
        }
        permissions: ({ trouble: permissions.trouble, found: permissions.found?.map(program =>
            Object.assign({ title: installed.known(program.id)?.name ?? "" }, program)) ?? null })
        onPermissionAsked: (kind, value, id) => permissions.set(kind, value, id)
        onScreensApplied: text => trial.exec(["quickshell", "ipc", "--path", "/usr/share/mgem/apps/shell.qml",
            "call", "screens", "attempt", text])
        onPicturesRequested: Quickshell.execDetached(["mgem-pictures"])
        prompt: terminalPrompt
        onToolboxesAsked: on => terminalPrompt.setToolboxes(on)
        onPromptComputerAsked: remove => win.choose(remove ? "promptRemove" : "promptPut")
        tools: tools.items
        onToolAsked: program => Quickshell.execDetached([program])
        onSaved: win.keep()
        onCancelled: win.leave()
    }

    Modes { id: modes }
    Tools { id: tools }

    AppletList { id: barApplets }
    SeenPrograms { id: backgroundPrograms }

    TextBox {
        id: finder
        objectName: "search"
        x: 18
        y: 14
        width: parent.width - 36
        visible: win.searching
        label: qsTr("Search")
        pixels: win.pixels
        onAccepted: picker.choose()
        Keys.onDownPressed: picker.enter()
    }

    PickList {
        id: picker
        anchors.fill: parent
        anchors.topMargin: win.searching ? win.pixels.snap(finder.y + finder.height + 14) : 0
        visible: win.choosing !== "" && win.choosing !== "colour" && !win.reaching && !win.typingCommand
        clip: true
        first: finder.text !== ""
        searched: finder.text
        items: win.searching ? Search.found(win.searched, finder.text) : win.choosingDevice
            ? sound[win.choosing + "s"].map(device => ({ name: device.title, value: String(device.id) }))
            : ({ font: win.fonts, layout: win.layouts, mode: win.modes, program: defaults.found?.[win.purpose].choices ?? [],
                pointer: pointers.devices.map(device => ({ name: device.title, value: device.name })),
                stripScreen: panel.stripScreens.map(screen => ({ name: screen.title, value: screen.name })) })[win.choosing] ?? []
        current: win.choosingDevice ? String(sound[win.choosing]?.id ?? "")
            : ({ font: panel.values[win.fontSetting], mode: panel.screen?.wanted.mode,
                pointer: panel.pointer?.name, stripScreen: panel.stripScreen?.name, program: defaults.found?.[win.purpose].usual, zone: time.zone,
                region: panel.values.region, computerRegion: computerRegion.region })[win.choosing] ?? ""
        pixels: win.pixels
        onChosen: value => win.pick(value)
    }

    LeastHeight {
        id: colourPage
        anchors.fill: parent
        visible: win.choosing === "colour"
        least: colours.implicitHeight

        ColourPicker {
            id: colours
            readonly property string value: panel.values[win.colouring]
            anchors.fill: parent
            colour: Look.colourOf(win.colouring, value === "none" ? "theme" : value, win.settings.colours)
            pixels: win.pixels
            onChosen: colour => win.change({ [win.colouring]: colour })
            onFinished: win.choosing = ""
            kept: keptColours.palettes.reduce((all, palette) => all.concat(palette.colours.map(one => one.colour)), [])
            onPickAsked: picking.start()

            KeptColours { id: keptColours }
            ScreenPick {
                id: picking
                // The person can have gone on to something else meanwhile.
                onPicked: colour => {
                    if (win.choosing === "colour")
                        colours.chosen(colour);
                }
            }
        }
    }

    Loader {
        id: reach
        anchors.fill: parent
        active: win.reaching
        sourceComponent: PromptSteps {
            window: win
            pixels: win.pixels
            remove: win.choosing === "promptRemove"
            onGone: win.choosing = ""
        }
    }

    Loader {
        id: commandBox
        anchors.fill: parent
        active: win.typingCommand
        sourceComponent: StepPanel {
            id: box
            // Why the last try was not taken.
            property string why
            pixels: win.pixels
            lines: [{ name: "", detail: win.changing ? qsTr("What starts at login can be changed here.")
                : qsTr("A command of your own, to start at login.") }]
            fields: [{ id: "name", name: qsTr("Name"), text: win.changing?.title ?? "" },
                { id: "command", name: qsTr("Command"), text: win.changing?.line ?? "" }]
            words: why || qsTr("Type the command as in a terminal. Pipes, && and $NAMES do not work here; "
                + "put those in a script.")
            wrong: why !== ""
            actions: [{ id: "cancel", name: qsTr("Cancel") },
                { id: "keep", name: win.changing ? qsTr("Change") : qsTr("Add"), primary: true,
                    off: logins.busy || !(box.entries.name ?? "").trim() || !(box.entries.command ?? "").trim() }]
            onActed: id => {
                if (id === "cancel")
                    win.endCommand();
                else if (win.changing)
                    logins.change(win.changing.name, box.entries.name, box.entries.command);
                else
                    logins.addCommand(box.entries.name, box.entries.command);
            }
            Component.onCompleted: begin()

            Connections {
                target: logins
                function onDone(why) {
                    if (why === "") {
                        win.endCommand();
                    } else {
                        box.why = why;
                        logins.trouble = "";
                    }
                }
            }
        }
    }

    Question {
        id: deleting
        parentWindow: win
        property var program: null
        title: qsTr("Delete")
        text: qsTr("Delete \"%1\"? It no longer starts at login. The program itself stays installed.\n\n"
            + "The command is lost with it:\n%2").arg(program?.title ?? "").arg(program?.line ?? "")
        answer: qsTr("Delete")
        careful: true
        onAnswered: logins.remove(program.name)
    }

    ComputerKeyboard { id: computer }
    ScreenList { id: screenList }
    Pointers {
        id: pointers
        // A search finds their settings too.
        whole: panel.pointersShown || panel.finding || win.choosing === "pointer"
        kept: panel.values.pointers.map(own => own.name)
    }
    Sound {
        id: sound
        whole: true
        // The microphone is open only while its level is seen.
        listening: win.visible && win.choosing === "" && panel.soundShown
    }

    Process {
        // Printed by a format of its own: the usual one puts a "\\" before a "-" in a name.
        command: ["fc-list", "-f", "%{family[0]}\\n", ":spacing=mono"]
        running: true
        stdout: StdioCollector { onStreamFinished: win.fixedFamilies = text.split("\n") }
    }

    Process {
        command: ["locale", "-av"]
        environment: ({ LC_ALL: "C.UTF-8" })
        running: panel.timeShown && win.regions.length === 0
        stdout: StdioCollector { onStreamFinished: win.regions = Regions.known(text) }
    }

    SystemRegion { id: computerRegion; whole: panel.timeShown }
    TimeDate { id: time; whole: panel.timeShown }
    Power { id: power; whole: panel.powerShown }
    // A search finds what there is to choose for too.
    // One reading of what is installed serves both. Only the list to add from has pictures.
    ProgramList { id: installed; pictured: logins.whole }
    DefaultPrograms { id: defaults; installed: installed; whole: panel.programsShown || panel.finding }
    TerminalPrompt { id: terminalPrompt; whole: panel.promptShown || panel.finding; values: panel.values }
    Fingers { id: fingers; whole: win.visible }
    LoginPrograms { id: logins; installed: installed; whole: panel.loginsShown || panel.finding || win.choosing === "login" || win.typingCommand }

    Permissions { id: permissions; whole: panel.permissionsShown || panel.finding }

    // Asks mgem-shell, which outlasts this window. Its answer is in the last line.
    Process {
        id: trial
        stdout: StdioCollector {
            onStreamFinished: {
                const answer = text.trim().split("\n").pop();
                panel.screenProblem = answer === "ok" ? "" : answer || qsTr("This works in an MGEM session.");
            }
        }
    }

    FileView {
        id: rules
        path: "/usr/share/X11/xkb/rules/evdev.lst"
        blockAllReads: true
    }

    SystemFacts { id: system }
    ComputerName { id: naming; onAnswered: system.running = true }

    ThemeList { id: list; dark: panel.values.dark }
}
