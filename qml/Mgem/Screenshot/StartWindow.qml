// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Menus
import Mgem.Settings
import Mgem.Toolkit

/*!
    A small window that asks what there is to be a picture or a recording of, and how. It is not in the picture: its
    program ends first.
*/
SmallWindow {
    id: win

    required property Settings settings
    /*! What it is to be of: "part", "window" or "screen". */
    property string what: "part"
    /*! Whether it is to be a recording. */
    property bool moving: false
    /*! The paths of the newest picture and the newest recording, or empty where there is none. */
    property string lastPicture
    property string lastRecording
    /*! Why nothing came of it the last time, or empty. */
    property string trouble

    /*! It is to be taken now. */
    signal wanted
    /*! The newest one, with this path, is to be shown. */
    signal lastWanted(path: string)
    /*! The window is done with. */
    signal finished

    readonly property var values: settings.values
    readonly property string last: moving ? lastRecording : lastPicture
    readonly property string pointer: moving ? "recordPointer" : "screenshotPointer"
    readonly property string takeName: moving ? qsTr("Record") : qsTr("Take picture")

    /*! Shows why something did not go well. */
    function say(text: string) {
        trouble = text;
    }

    function keep(name: string, value: var) {
        say(settings.save({ [name]: value }));
    }

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu]

    title: qsTr("Screenshot")
    implicitWidth: pixels.snap(Theme.fontSize * 36)
    implicitHeight: pixels.snap(Math.min(view.wanted + 2 * Theme.fontSize, room.height))
    paged: view
    onCloseRequested: finished()
    onClosed: finished()

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: win.finished() }
    // It starts from any of the choices too, which Space chooses.
    Shortcut {
        sequences: ["Return", "Enter"]
        autoRepeat: false
        enabled: !lastButton.activeFocus && !buttons.closeFocused
        onActivated: win.wanted()
    }

    component Choice: Button { pixels: win.pixels }
    component Line: Item {
        id: line
        property string label
        default property alias choices: choices.data
        width: rows.width
        height: choices.height
        Label { y: win.pixels.snap(7); text: line.label }
        Flow {
            id: choices
            x: win.pixels.snap(Theme.fontSize * 9 + 2)
            width: parent.width - x
            spacing: 8
        }
    }

    Flickable {
        id: view
        anchors.fill: parent
        readonly property real wanted: rows.implicitHeight + bottom.height + 24
        contentHeight: Math.max(height, wanted)
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        // No button has the keyboard when the window opens, so none has a line under its text.
        focus: true

        Column {
            id: rows
            x: 18
            y: 18
            width: parent.width - 36
            spacing: 14

            Line {
                label: qsTr("Take")
                Choice { text: qsTr("Picture"); checked: !win.moving; onClicked: win.moving = false }
                Choice { text: qsTr("Recording"); checked: win.moving; onClicked: win.moving = true }
            }
            Line {
                label: qsTr("Of")
                Repeater {
                    model: [["part", qsTr("A part")], ["window", qsTr("The window")], ["screen", qsTr("The screen")]]
                    Choice {
                        required property var modelData
                        text: modelData[1]
                        checked: win.what === modelData[0]
                        onClicked: win.what = modelData[0]
                    }
                }
            }
            Line {
                label: qsTr("After")
                Repeater {
                    model: [0, 3, 5, 10]
                    Choice {
                        required property int modelData
                        text: modelData || qsTr("No time")
                        checked: win.values.screenshotDelay === modelData
                        onClicked: win.keep("screenshotDelay", modelData)
                    }
                }
                Label { height: win.pixels.snap(Theme.fontSize + 14); verticalAlignment: Text.AlignVCenter; text: qsTr("seconds") }
            }
            Line {
                label: qsTr("What is in it")
                Choice {
                    text: qsTr("Pointer")
                    checked: win.values[win.pointer]
                    onClicked: win.keep(win.pointer, !checked)
                }
                Choice {
                    text: qsTr("Frame of a window")
                    checked: win.values.screenshotFrame
                    onClicked: win.keep("screenshotFrame", !checked)
                }
            }
            Label {
                visible: text !== ""
                width: parent.width
                text: win.trouble || (win.moving ? qsTr("A moving GIF of up to 60 seconds or 50 MB.") : "")
                color: win.trouble ? Theme.error : Theme.dim
                font.pixelSize: Theme.smallFontSize
                wrapMode: Text.Wrap
            }
        }
        // At the bottom, as a window does not become smaller again when there is less to say.
        Item {
            id: bottom
            y: win.pixels.snap(view.contentHeight - height)
            width: view.width
            height: buttons.height + 32
            Choice {
                id: lastButton
                x: rows.x
                y: buttons.y
                text: win.moving ? qsTr("Last recording") : qsTr("Last picture")
                enabled: win.last !== ""
                onClicked: win.lastWanted(win.last)
            }
            // The others keep to what that one leaves.
            Item {
                x: win.pixels.snap(lastButton.width)
                width: parent.width - x
                height: parent.height
                ButtonRow {
                    id: buttons
                    actions: [{ id: "take", name: win.takeName, primary: true }]
                    closing: () => win.finished()
                    pixels: win.pixels
                    onActed: win.wanted()
                }
            }
        }
    }

    AppMenu {
        id: fileMenu
        title: qsTr("File")
        MenuItem { text: win.takeName; keys: "Return"; onTriggered: win.wanted() }
        MenuItem { text: lastButton.text; enabled: win.last !== ""; onTriggered: win.lastWanted(win.last) }
        MenuItem { line: true }
        MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.finished() }
    }
}
