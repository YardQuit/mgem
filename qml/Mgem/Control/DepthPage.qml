// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings

/*!
    How windows stand out from each other: shadows, dimming and a gap, in dark and in light, for all modes or for one of
    them by itself.
*/
Page {
    id: page

    /*! Whether Hyprland can give each mode its own, dim behind a question by what is set, and draw the gap. */
    property bool able: true
    // Whether the values for dark were asked for, or null for those of the look in use.
    property var asked: null
    readonly property bool inUse: values.dark
    onInUseChanged: asked = null
    /*! Whether the values for dark are shown. */
    readonly property bool dark: asked ?? inUse
    /*! The mode whose values are shown, or empty for those of all modes. */
    property string mode

    title: qsTr("Depth")
    words: qsTr("windows stand out")

    // The four values that hold in what is shown.
    QtObject {
        id: shown
        readonly property var values: Depth.valuesIn(page.values.depth, page.dark, page.mode)

        signal changed(changes: var)
        onChanged: changes => page.changed({ depth: Depth.changed(page.values.depth, page.dark, page.mode, changes) })
    }

    // Windows meet there without a gap between them, and would cast their shadows on each other.
    readonly property bool shadowless: mode !== "" && mode !== "desktop" && values.gap === 0

    SettingChoice {
        page: page
        label: qsTr("Values for")
        fullName: qsTr("Depth in dark or light")
        words: qsTr("shadow dim mode")
        setting: "depthDark"
        chosen: page.dark
        ask: value => page.asked = value
        choices: [{ name: qsTr("Light"), value: false }, { name: qsTr("Dark"), value: true }]
    }
    SettingChoice {
        page: page
        label: qsTr("In")
        fullName: qsTr("Depth in one mode")
        words: qsTr("shadow dim desktop strip grid own")
        setting: "depthMode"
        chosen: page.mode
        ask: value => page.mode = value
        choices: [{ name: qsTr("All modes"), value: "" }, { name: qsTr("Desktop"), value: "desktop" },
            { name: qsTr("Strip"), value: "strip" }, { name: qsTr("Grid"), value: "grid" }]
    }

    LineText {
        objectName: "depthWaits"
        page: page
        width: page.width
        visible: !page.able
        text: qsTr("Modes with their own values, Behind a question and Black gap count from your next login.")
    }

    // Whether what is shown has its own value of what is called \a name.
    function owns(name: string): bool {
        return Depth.isOwn(values.depth, dark, mode, name);
    }

    // One of the values. In a mode a line says whether that has its own, and only then there is a slider for it.
    component OwnLine: SettingOwn {
        page: page
        offered: page.mode !== ""
        // A search finds the slider, which is there for all modes.
        fullName: ""
        name: setting + "Own"
        own: page.owns(setting)
        property string setting
        // It begins with the value for all.
        onAsked: own => shown.changed({ [setting]: own ? shown.values[setting] : undefined })
    }
    component Strength: SettingSlider {
        page: page
        source: shown
        limits: Depth.limits[setting]
        offered: page.mode === "" || page.owns(setting)
        unit: "%"
        zero: qsTr("Off")
    }

    OwnLine { setting: "shadow"; label: qsTr("Shadow"); offered: page.mode !== "" && !page.shadowless }
    Strength {
        setting: "shadow"
        label: page.mode === "" ? qsTr("Shadow") : qsTr("Its strength")
        fullName: qsTr("Shadow")
        words: qsTr("window depth")
        offered: page.mode === "" || page.owns(setting) && !page.shadowless
    }
    LineText {
        objectName: "depthShadowless"
        page: page
        width: page.width
        visible: page.shadowless
        text: qsTr("No shadows here: with Gap at 0 the windows meet.")
    }

    OwnLine { setting: "others"; label: qsTr("Windows not in use") }
    Strength {
        setting: "others"
        label: page.mode === "" ? qsTr("Windows not in use") : qsTr("Their dimming")
        fullName: qsTr("Dim windows not in use")
        words: qsTr("inactive others darker")
    }

    OwnLine { setting: "behind"; label: qsTr("Behind a question") }
    Strength {
        setting: "behind"
        label: page.mode === "" ? qsTr("Behind a question") : qsTr("Its dimming")
        fullName: qsTr("Dim the window behind a question")
        words: qsTr("dialog parent darker modal")
    }

    // Over others is only what floats, also in a strip and a grid.
    OwnLine { setting: "gap"; label: qsTr("Black gap") }
    Strength {
        setting: "gap"
        label: page.mode === "" ? qsTr("Black gap") : qsTr("Its width")
        fullName: qsTr("Black gap around windows over others")
        words: qsTr("border outline floating")
        unit: "px"
    }
    LineText {
        page: page
        width: page.width
        visible: page.mode === "strip" || page.mode === "grid"
        text: qsTr("The gap is around windows that float over the others.")
    }
    LineText {
        objectName: "depthUnseen"
        page: page
        width: page.width
        visible: page.dark !== page.inUse
        text: page.dark ? qsTr("These are seen when the mode is Dark.") : qsTr("These are seen when the mode is Light.")
    }
}
