// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings
import Mgem.Toolkit

/*! A small window that asks what there is to be a picture of, and how. It is not in the picture: it closes first. */
SmallWindow {
    id: win

    required property Settings settings
    /*! The shortcuts, as they are saved. */
    required property var keys

    /*! A picture is wanted of "part", "window" or "screen". */
    signal wanted(what: string)
    /*! The window is done with. */
    signal finished

    readonly property var values: settings.values
    property string trouble: ""

    function keep(change: var) {
        trouble = settings.save(change);
    }

    function keysFor(name: string): string {
        return ShortcutRules.spoken((keys?.[name] ?? ShortcutRules.usual[name])[0] ?? "");
    }

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu]

    title: qsTr("Screenshot")
    info: trouble || qsTr("Saved in Screenshots and copied")
    implicitWidth: pixels.snap(Theme.fontSize * 34)
    implicitHeight: pixels.snap(rows.implicitHeight + 36 + 3 * Theme.fontSize)
    onCloseRequested: finished()
    onClosed: finished()

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: win.finished() }

    component Line: Column {
        id: line
        property string label
        default property alias choices: choices.data
        width: rows.width
        spacing: 8
        Label { text: line.label }
        Flow { id: choices; width: parent.width; spacing: 8 }
    }
    component Take: Button {
        required property string what
        property string name
        readonly property string key: win.keysFor("picture_" + what)
        text: key ? qsTr("%1  %2").arg(name).arg(key) : name
        pixels: win.pixels
        onClicked: win.wanted(what)
    }

    Flickable {
        id: view
        anchors.fill: parent
        contentHeight: rows.implicitHeight + 36
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: rows
            x: 18
            y: 18
            width: parent.width - 36
            spacing: 18

            Line {
                label: qsTr("Take a picture of")
                Take { objectName: "part"; what: "part"; name: qsTr("A part"); primary: true; focus: true }
                Take { objectName: "window"; what: "window"; name: qsTr("The window") }
                Take { objectName: "screen"; what: "screen"; name: qsTr("The screen") }
            }
            Line {
                label: qsTr("From this window, after")
                Repeater {
                    model: [0, 3, 5, 10]
                    Button {
                        required property int modelData
                        objectName: "delay" + modelData
                        text: modelData ? qsTr("%1 seconds").arg(modelData) : qsTr("No time")
                        checked: win.values.screenshotDelay === modelData
                        pixels: win.pixels
                        onClicked: win.keep({ screenshotDelay: modelData })
                    }
                }
            }
            Line {
                label: qsTr("In every picture")
                Button {
                    objectName: "pointer"
                    text: qsTr("The pointer")
                    checked: win.values.screenshotPointer
                    pixels: win.pixels
                    onClicked: win.keep({ screenshotPointer: !win.values.screenshotPointer })
                }
                Button {
                    objectName: "frame"
                    text: qsTr("The frame of a window")
                    checked: win.values.screenshotFrame
                    pixels: win.pixels
                    onClicked: win.keep({ screenshotFrame: !win.values.screenshotFrame })
                }
            }
        }
    }

    AppMenu {
        id: fileMenu
        title: qsTr("File")
        MenuItem { text: qsTr("Picture of a part"); onTriggered: win.wanted("part") }
        MenuItem { text: qsTr("Picture of the window"); onTriggered: win.wanted("window") }
        MenuItem { text: qsTr("Picture of the screen"); onTriggered: win.wanted("screen") }
        MenuItem { line: true }
        MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.finished() }
    }
}
