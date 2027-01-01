// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*!
    The lower part of a FilePicker: the name, the type and what else a program asks, each on a line of its own, and the
    buttons. The lines scroll when there are too many.
*/
Item {
    id: foot

    property PixelGrid pixels: PixelGrid {}
    /*! How high the lines may be. */
    property real most: Infinity
    /*! What is said above the lines, or empty. */
    property string words
    /*! What the box is for, or empty for no box. */
    property string label
    /*! The names of the types of files, or none for no line with them, and the place of the one in use. */
    property var types: []
    property int type: 0
    /*! Whether the last type is set apart from those of the program. */
    property bool apart: false
    /*! What more there is to choose, each with a \c label and its \c options, none for a yes or no, and the place of
        what is chosen in each, with 1 for yes. */
    property var choices: []
    property var chosen: []
    /*! Said at the left of the buttons. */
    property string note
    /*! Returns whether a \a text takes no more than this \a part of a line of the \l note, which has two. */
    function fits(text: string, part: real): bool {
        return letters.advanceWidth(text) <= said.width * part;
    }
    FontMetrics { id: letters; font.family: Theme.fontFamily; font.pixelSize: Theme.smallFontSize }
    /*! Whether that is something that has to be seen. */
    property bool urgent: false
    property alias accept: ok.text
    /*! Whether there is something to answer with. */
    property alias ready: ok.enabled

    readonly property alias box: entry
    readonly property alias button: ok
    /*! Is given the keys of the button that answers before that is. */
    property Item watcher: null
    /*! Whether a menu of one of the lines is open. */
    property bool open: false
    /*! The height of the lines without the first one. */
    readonly property real further: Math.max(0, lines.height - entry.implicitHeight)

    signal typeRequested(type: int)
    signal choiceRequested(choice: int, option: int)
    /*! Return was pressed in the box. */
    signal entered
    signal accepted
    signal cancelled

    readonly property real shownLines: Math.min(lines.height, Math.max(most, entry.implicitHeight))
    implicitHeight: pixels.snap(shownLines + (lines.height > 0 ? 20 : 4) + ok.height + 28)

    component Line: Item {
        id: line
        required property string name
        default property alias contents: rest.data
        width: lines.width
        height: Math.max(words.height, rest.childrenRect.height)

        Label {
            id: words
            width: Math.min(170 * Theme.fontSize / 14, parent.width * 0.35)
            // Beside the middle of a button when it has one line.
            y: lineCount > 1 ? 0 : foot.pixels.snap((Theme.fontSize + 16 - height) / 2)
            text: line.name
            wrapMode: Text.Wrap
        }
        Item { id: rest; x: foot.pixels.snap(words.width + 10); width: parent.width - x; height: childrenRect.height }
    }

    component Options: MenuButton {
        width: Math.min(implicitWidth, parent.width)
        pixels: foot.pixels
        onOpenChanged: foot.open = open
    }

    Rectangle { width: parent.width; height: foot.pixels.line; color: Theme.ink }

    LeastHeight {
        id: page
        y: foot.pixels.snap(14)
        width: parent.width
        height: foot.shownLines
        least: lines.height

        Column {
            id: lines
            x: 14
            width: page.width - 28
            spacing: 10

            Label {
                objectName: "words"
                width: parent.width
                visible: text !== ""
                text: foot.words
                wrapMode: Text.Wrap
            }

            Line {
                name: foot.label
                visible: name !== ""
                TextBox {
                    id: entry
                    objectName: "entry"
                    width: parent.width
                    label: foot.label
                    pixels: foot.pixels
                    onAccepted: foot.entered()
                }
            }

            Line {
                name: qsTr("Type")
                visible: foot.types.length > 0
                Options {
                    objectName: "type"
                    options: foot.types
                    current: foot.type
                    parting: foot.apart ? foot.types.length - 1 : 0
                    onChosen: place => foot.typeRequested(place)
                }
            }

            Label {
                objectName: "asked"
                width: parent.width
                visible: foot.choices.length > 0
                text: qsTr("The program also asks:")
                wrapMode: Text.Wrap
            }

            Repeater {
                model: foot.choices

                Line {
                    id: choice
                    required property var modelData
                    required property int index
                    readonly property bool plain: modelData.options.length === 0
                    readonly property var options: plain ? [qsTr("No"), qsTr("Yes")] : modelData.options
                    name: modelData.label

                    // Two are a pair of buttons, and more a list to pick from.
                    Flow {
                        width: parent.width
                        spacing: 10
                        visible: choice.options.length <= 2
                        Repeater {
                            model: choice.plain ? [1, 0] : choice.options.length > 2 ? 0 : choice.options.length
                            Button {
                                required property int modelData
                                objectName: `choice-${choice.index}-${modelData}`
                                width: Math.min(implicitWidth, parent.width)
                                text: choice.options[modelData]
                                checked: foot.chosen[choice.index] === modelData
                                pixels: foot.pixels
                                onClicked: foot.choiceRequested(choice.index, modelData)
                            }
                        }
                    }
                    Options {
                        objectName: `choice-${choice.index}`
                        visible: choice.options.length > 2
                        options: choice.options
                        current: foot.chosen[choice.index] ?? 0
                        onChosen: place => foot.choiceRequested(choice.index, place)
                    }
                }
            }
        }
    }

    ScrollBar {
        x: parent.width - width - 3
        y: page.y
        height: page.height
        visible: page.low
        overlay: true
        flickable: page
        pixels: foot.pixels
    }

    Label {
        id: said
        objectName: "note"
        x: 14
        y: foot.pixels.snap(ok.y + (ok.height - height) / 2)
        width: cancel.x - x - 14
        text: foot.note
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        color: foot.urgent ? Theme.error : Theme.ink
        font.pixelSize: text.length > 24 ? Theme.smallFontSize : Theme.fontSize
    }

    Button {
        id: cancel
        objectName: "cancel"
        x: foot.pixels.snap(ok.x - width - 14)
        y: ok.y
        text: qsTr("Cancel")
        pixels: foot.pixels
        onClicked: foot.cancelled()
    }

    Button {
        id: ok
        objectName: "ok"
        x: foot.pixels.snap(parent.width - width - 26)
        y: foot.pixels.snap(parent.height - height - 18)
        width: implicitWidth + 16
        primary: true
        pixels: foot.pixels
        Keys.forwardTo: foot.watcher ? [foot.watcher] : []
        onClicked: foot.accepted()
    }
}
