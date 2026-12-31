// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Hyprland
import Mgem.Toolkit

/*! The screens. Unlike the other pages, nothing changes before Apply. */
Page {
    id: page

    /*! The connected screens, as ScreenRules.connected returns them. */
    property var screens: []
    /*! Why the last change was not made, or empty. */
    property string problem: ""

    /*! Another resolution for the chosen screen is to be chosen from the list. */
    signal modeRequested
    /*! The screens are to be tried like this, in the form of screens.json. */
    signal applied(text: string)

    property var draft: []
    property bool edited: false
    property int current: 0
    /*! The screen that is chosen, or null. */
    readonly property var screen: draft[current] ?? null
    /*! The name of the main screen. */
    readonly property string main: {
        const values = {};
        for (const screen of draft)
            values[screen.name] = screen.wanted;
        return ScreenRules.mainOf(draft.filter(screen => screen.wanted.on).map(screen => screen.name), values);
    }

    function want(changes: var) {
        draft = draft.map((screen, index) => index !== current ? screen
            : Object.assign({}, screen, { wanted: Object.assign({}, screen.wanted, changes) }));
        edited = true;
    }

    /*! Changes the resolution of the chosen screen. Its scale goes along when it no longer fits. */
    function setMode(mode: string) {
        want({ mode: mode });
        const scales = ScreenRules.scalesFor(screen, screen.wanted);
        if (!scales.includes(screen.wanted.scale))
            want({ scale: scales.reduce((best, scale) =>
                Math.abs(scale - screen.wanted.scale) < Math.abs(best - screen.wanted.scale) ? scale : best, 1) });
    }

    /*! Makes the chosen screen the main one. */
    function makeMain() {
        draft = draft.map((screen, index) => Object.assign({}, screen,
            { wanted: Object.assign({}, screen.wanted, { main: index === current }) }));
        edited = true;
    }

    function apply() {
        const wanted = {};
        for (const screen of draft)
            wanted[screen.name] = screen.wanted;
        applied(JSON.stringify(wanted));
        edited = false;
    }

    function reset() {
        draft = screens;
        edited = false;
        current = Math.max(0, Math.min(current, screens.length - 1));
    }

    /*! The rates that the chosen screen can go down to on battery. */
    readonly property var lower: screen ? ScreenRules.batteryRates(screen, screen.wanted) : []

    title: qsTr("Displays")
    words: qsTr("screens monitors")
    onScreensChanged: reset()
    Component.onCompleted: reset()

    ScreenMap {
        objectName: "map"
        visible: page.draft.length > 1
        width: page.width
        height: page.pixels.snap(130)
        screens: page.draft
        current: page.current
        main: page.main
        pixels: page.pixels
        onChosen: index => page.current = index
        onMoved: (index, x, y) => {
            page.draft = ScreenRules.placed(page.draft, index, x, y, 80);
            page.edited = true;
        }
    }

    SettingLine {
        page: page
        label: qsTr("Screen")
        words: qsTr("monitor")
        LineText {
            width: parent.width
            page: page
            text: page.screen?.title ?? qsTr("None found")
        }
    }

    SettingLine {
        page: page
        offered: page.draft.length > 1
        label: qsTr("In use")
        fullName: qsTr("Screen in use")
        words: qsTr("monitor off")
        Repeater {
            model: [{ name: qsTr("On"), value: true }, { name: qsTr("Off"), value: false }]
            Button {
                required property var modelData
                objectName: "screen-" + modelData.value
                text: modelData.name
                checked: page.screen?.wanted.on === modelData.value
                // The last one stays on.
                enabled: modelData.value || page.draft.some((other, index) => index !== page.current && other.wanted.on)
                pixels: page.pixels
                onClicked: page.want(modelData.value ? { on: true } : { on: false, x: null, y: null, main: false })
            }
        }
    }

    SettingLine {
        page: page
        offered: page.draft.length > 1
        label: qsTr("Main screen")
        words: qsTr("monitor primary")
        Button {
            objectName: "main"
            text: qsTr("Has the icons")
            checked: page.screen !== null && page.screen.name === page.main
            enabled: page.screen?.wanted.on ?? false
            pixels: page.pixels
            onClicked: page.makeMain()
        }
    }

    SettingLine {
        page: page
        label: qsTr("Resolution")
        words: qsTr("screen monitor size refresh hz")
        Button {
            objectName: "mode"
            width: parent.width
            text: page.screen?.wanted.mode === "preferred"
                ? qsTr("Automatic, %1 x %2").arg(page.screen.width).arg(page.screen.height)
                : ScreenRules.modeName(page.screen?.wanted.mode ?? "")
            enabled: page.screen !== null
            pixels: page.pixels
            onClicked: page.modeRequested()
        }
    }

    SettingLine {
        objectName: "batteryLine"
        page: page
        offered: page.lower.length > 0
        label: qsTr("On battery")
        fullName: qsTr("Refresh rate on battery")
        words: qsTr("screen monitor hz power saving")
        spacing: 6
        Repeater {
            model: [0].concat(page.lower)
            Button {
                required property int index
                required property real modelData
                objectName: "battery" + index
                text: modelData ? qsTr("%1 Hz").arg(Math.round(modelData * 100) / 100) : qsTr("Same")
                // A rate that another resolution does not have counts as none.
                checked: modelData === (page.lower.includes(page.screen?.wanted.battery) ? page.screen.wanted.battery : 0)
                pixels: page.pixels
                onClicked: page.want({ battery: modelData })
            }
        }
    }

    SettingLine {
        objectName: "vrrLine"
        page: page
        offered: page.screen?.canVary ?? false
        label: qsTr("Variable refresh rate")
        words: qsTr("vrr freesync g-sync adaptive sync screen monitor flicker games video")
        spacing: 6
        Repeater {
            model: [{ name: qsTr("Off"), value: "off" }, { name: qsTr("For full screen"), value: "full" },
                { name: qsTr("Always"), value: "always" }]
            Button {
                required property var modelData
                objectName: "vrr-" + modelData.value
                text: modelData.name
                checked: (page.screen?.wanted.vrr ?? "off") === modelData.value
                pixels: page.pixels
                onClicked: page.want({ vrr: modelData.value })
            }
        }
    }

    Label {
        objectName: "vrrWords"
        visible: page.screen?.canVary ?? false
        width: page.width
        text: qsTr("With it the screen shows each picture when it is ready, not at a fixed pace, so motion is more "
            + "even. For full screen does so only while a window fills the screen. Some screens then flicker in "
            + "brightness.")
        wrapMode: Text.Wrap
    }

    SettingLine {
        page: page
        label: qsTr("Scale")
        words: qsTr("screen monitor zoom bigger smaller dpi")
        spacing: 6
        Repeater {
            model: page.screen ? ScreenRules.scalesFor(page.screen, page.screen.wanted) : []
            Button {
                required property int index
                required property real modelData
                objectName: "scale" + index
                text: Math.round(modelData * 100) + "%"
                checked: Math.abs((page.screen?.wanted.scale ?? 0) - modelData) < 0.005
                pixels: page.pixels
                onClicked: page.want({ scale: modelData })
            }
        }
    }

    SettingLine {
        page: page
        label: qsTr("Turned")
        fullName: qsTr("Turned screen")
        words: qsTr("screen monitor rotate rotation orientation")
        Repeater {
            model: 4
            Button {
                required property int index
                objectName: "turn" + index
                text: index * 90 + "\u00b0"
                checked: page.screen?.wanted.turn === index
                pixels: page.pixels
                onClicked: page.want({ turn: index })
            }
        }
    }

    SettingLine {
        page: page
        Button {
            objectName: "apply"
            text: qsTr("Apply")
            enabled: page.edited
            pixels: page.pixels
            onClicked: page.apply()
        }
        Button {
            objectName: "undoScreens"
            text: qsTr("Undo")
            enabled: page.edited
            pixels: page.pixels
            onClicked: page.reset()
        }
    }

    Label {
        width: page.width
        text: page.problem || qsTr("Apply asks whether to keep the change. Without an answer the screens go back.")
        color: page.problem ? Theme.error : Theme.ink
        wrapMode: Text.Wrap
    }
}
