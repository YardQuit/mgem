// SPDX-License-Identifier: GPL-3.0-or-later
import QtCore
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.Fingers
import Mgem.Hyprland
import Mgem.Power
import Mgem.Programs
import Mgem.Settings
import Mgem.Sound
import Mgem.Toolkit

/*!
    The Control Panel. A change is saved at once, so that the whole desktop shows
    it. Save keeps it; Cancel and the close box put back what was there before. The
    screens, the sound, the power profile and the fingers are not among the settings and
    stay as they were made.
*/
FrameWindow {
    id: win

    required property Settings settings

    /*! The window is done with. */
    signal finished

    /*! The settings file as it was when the window opened. */
    property string before: ""
    /*! What was asked for and is not saved yet. */
    property var waiting: ({})
    /*! Why the last change could not be saved, or empty. */
    property string problem: ""
    /*!
        What is being chosen in place of the pages: "font", "layout", "mode", "output" or "input" from a
        list, or the "colour" for the setting \l colouring, or empty.
    */
    property string choosing: ""
    property string colouring: "frameColour"
    readonly property var fonts: Qt.fontFamilies().map(name => ({ name: name, value: name, family: name }))
    readonly property var modes: [{ name: qsTr("Automatic"), value: "preferred" }]
        .concat((panel.screen?.modes ?? []).map(mode => ({ name: ScreenRules.modeName(mode), value: mode })))
    readonly property bool choosingDevice: choosing === "output" || choosing === "input"
    readonly property var layouts: Keyboard.known(rules.text())

    function choose(what: string) {
        choosing = what;
        if (what === "colour")
            colours.takeFocus();
        else
            picker.showCurrent();
    }

    function pick(value: string) {
        if (choosing === "font") {
            change({ font: value });
            return;
        }
        if (choosing === "mode") {
            panel.setMode(value);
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

    function change(changes: var) {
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

    function finish(keep: bool) {
        if (keep) {
            write();
            // A file with a mistake in it takes nothing; the panel says so.
            if (problem !== "")
                return;
        } else {
            pace.stop();
            settings.restore(before);
        }
        before = settings.snapshot();
        finished();
    }

    function back() {
        if (choosing !== "")
            choosing = "";
        else
            finish(false);
    }

    title: choosing === "font" ? qsTr("Control Panel/Font/")
        : choosing === "colour" ? qsTr("Control Panel/Colour/")
        : choosing === "layout" ? qsTr("Control Panel/Layout/")
        : choosing === "mode" ? qsTr("Control Panel/Resolution/")
        : choosing === "output" ? qsTr("Control Panel/Output/")
        : choosing === "input" ? qsTr("Control Panel/Input/") : qsTr("Control Panel")
    form: Frame.Accessory
    resizable: true
    flickable: choosing === "colour" ? null : choosing !== "" ? picker : page
    implicitWidth: Theme.fontSize * 46
    implicitHeight: panel.implicitHeight + Theme.fontSize + 16
    // Everything is in view without scrolling, unless the screen itself has no room for it.
    minimumSize: Qt.size(implicitWidth, Math.min(implicitHeight, (screen?.height ?? 720) - 2 * Theme.fontSize - 20))
    onCloseRequested: entirely => entirely ? finish(false) : back()
    onClosed: finish(false)

    Component.onCompleted: before = settings.snapshot()

    // A slider asks for more changes than need saving.
    Timer { id: pace; interval: 80; onTriggered: win.write() }

    Shortcut { sequences: [StandardKey.Cancel]; onActivated: win.back() }

    Flickable {
        id: page
        anchors.fill: parent
        visible: win.choosing === ""
        contentWidth: width
        contentHeight: panel.implicitHeight
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Panel {
            id: panel
            width: page.width
            height: Math.max(implicitHeight, page.height)
            values: Object.assign({}, win.settings.values, win.waiting)
            colours: win.settings.colours
            themes: list.items
            facts: system.facts
            computer: computer.keyboard
            layouts: win.layouts
            notice: win.problem
            pixels: win.pixels
            onChanged: changes => win.change(changes)
            onFontRequested: win.choose("font")
            onColourRequested: setting => {
                win.colouring = setting;
                win.choose("colour");
            }
            onLayoutRequested: win.choose("layout")
            screens: screenList.screens
            sound: sound
            power: power
            fingers: fingers
            onModeRequested: win.choose("mode")
            onDeviceRequested: kind => win.choose(kind)
            onSoundAsked: (id, changes) => sound.change(id, changes)
            onProfileAsked: name => power.use(name)
            onFingerAsked: finger => finger === "" ? fingers.stop() : fingers.add(finger)
            onFingerRemoved: finger => fingers.remove(finger)
            onScreensApplied: text => trial.exec(["quickshell", "ipc", "--path", "/usr/share/mgem/apps/shell.qml",
                "call", "screens", "attempt", text])
            onPicturesRequested: Quickshell.execDetached(["sh", "-c", '[ -d "$1" ] || set --; exec mgem-files "$@"',
                "sh", Listing.pathOf(StandardPaths.writableLocation(StandardPaths.PicturesLocation).toString())])
            tools: tools.items
            onToolAsked: program => Quickshell.execDetached([program])
            onSaved: win.finish(true)
            onCancelled: win.finish(false)
        }
    }

    Tools { id: tools }

    PickList {
        id: picker
        anchors.fill: parent
        visible: win.choosing !== "" && win.choosing !== "colour"
        clip: true
        items: win.choosingDevice
            ? sound[win.choosing + "s"].map(device => ({ name: device.title, value: String(device.id) }))
            : ({ font: win.fonts, layout: win.layouts, mode: win.modes })[win.choosing] ?? []
        current: win.choosingDevice ? String(sound[win.choosing]?.id ?? "")
            : ({ font: panel.values.font, mode: panel.screen?.wanted.mode })[win.choosing] ?? ""
        pixels: win.pixels
        onChosen: value => win.pick(value)
    }

    ColourPicker {
        id: colours
        readonly property string value: panel.values[win.colouring]
        anchors.fill: parent
        visible: win.choosing === "colour"
        colour: value.startsWith("#") ? value
            : win.colouring === "deskColour" ? win.settings.colours.desk : Look.frameColourOf(value, win.settings.colours)
        pixels: win.pixels
        onChosen: colour => win.change({ [win.colouring]: colour })
        onFinished: win.choosing = ""
    }

    ComputerKeyboard { id: computer }
    ScreenList { id: screenList }
    Sound {
        id: sound
        whole: true
        // The microphone is open only while its level is seen.
        listening: win.visible && win.choosing === "" && panel.soundShown
    }

    Power { id: power; whole: panel.powerShown }
    Fingers { id: fingers; whole: win.visible }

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

    ThemeList { id: list; dark: panel.values.dark }
}
