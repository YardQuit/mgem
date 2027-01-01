// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Capture
import Mgem.Toolkit

/*!
    Asks whether a program may do something, where the answer is kept for good. Toolkit's Question is for what a person
    has just begun; this one comes by itself, while something else may be typed or clicked at. So the answers wait until
    the hands have been still while the window is in use, Return gives none, and Escape and the close box leave at any
    time without one.

    The words are those that the program and the desktop portal have sent. Above them stands who asks.
*/
FrameWindow {
    id: question

    /*!
        What is asked, as mgem-access-portal has it: the \c asker by its ID or empty, \c title, \c subtitle and \c body,
        the words on the buttons, \c deny and \c allow, and the \c choices, each with its \c label, its \c options and
        in \c chosen the place of one of those.
    */
    required property var asked
    /*! For each choice the place of the option that is chosen now. */
    property var chosen: (asked.choices ?? []).map(choice => choice.chosen)

    /*! Whether the person has chosen that the keyboard goes to the window under the pointer. */
    property alias keyboardFollows: guard.keyboardFollows

    /*! One of the two buttons was pressed. */
    signal answered(allowed: bool)
    /*! It was left without an answer. */
    signal abandoned

    function choose(at: int, option: int) {
        chosen = chosen.map((one, index) => index === at ? option : one);
    }

    function give(allowed: bool) {
        // Also when a program for people who cannot see the screen presses the button.
        if (guard.open)
            answered(allowed);
    }

    title: qsTr("Permission")
    visible: false
    form: Frame.Accessory
    implicitWidth: pixels.snap(Theme.fontSize * 32)
    // All but the text.
    readonly property real rest: note.height + allow.height + Theme.fontSize + 14 + 72
    // A little more than the text has, as the size of a window is rounded.
    readonly property real needed: Math.ceil(words.implicitHeight) + 2
    // Low enough for hyprland/permission.lua to find a place where the pointer is not on the answers.
    readonly property real highest: Math.min((screen?.height ?? Infinity) * 0.8, room.height - 100)
    implicitHeight: Math.min(Math.ceil(needed + rest), pixels.snap(highest))
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    paged: scroll
    onCloseRequested: abandoned()
    onClosed: abandoned()
    onVisibleChanged: {
        if (visible) {
            hands.anew();
            scroll.forceActiveFocus();
        }
    }

    Shortcut { sequences: [StandardKey.Cancel]; onActivated: question.abandoned() }
    Shortcut { sequence: "Up"; onActivated: bar.step(-1) }
    Shortcut { sequence: "Down"; onActivated: bar.step(1) }

    StillHands { id: hands; objectName: "hands" }

    // Return goes nowhere. In a terminal it often comes after Tab and a moment's thought.
    Item {
        id: noReturn
        Keys.onReturnPressed: {}
        Keys.onEnterPressed: {}
    }

    // Not disabled until then: it would lose the keyboard, and what is typed would go past the guard.
    component Answer: Button {
        opacity: guard.open ? 1 : 0.5
        pixels: question.pixels
        Keys.forwardTo: [noReturn, guard]
    }

    Flickable {
        id: scroll
        x: 18
        y: 18
        width: parent.width - 36
        height: Math.min(question.needed, question.height - question.rest)
        contentHeight: words.implicitHeight
        clip: bar.most > 0
        boundsBehavior: Flickable.StopAtBounds
        Keys.forwardTo: [noReturn, guard]

        Column {
            id: words
            width: parent.width
            spacing: 10

            component Words: Label {
                width: words.width
                visible: text !== ""
                wrapMode: Text.Wrap
            }

            Words {
                objectName: "asker"
                text: question.asked.asker ? qsTr("%1 asks:").arg(question.asked.asker)
                    : qsTr("A program that does not say which one it is asks. The answer counts for all of those:")
            }
            Words { objectName: "title"; text: question.asked.title; font.bold: true }
            Words { objectName: "subtitle"; text: question.asked.subtitle }
            Words { objectName: "body"; text: question.asked.body }

            Repeater {
                model: question.asked.choices ?? []

                Column {
                    id: choice
                    required property var modelData
                    required property int index
                    width: words.width
                    spacing: 6

                    Words { text: choice.modelData.label }
                    Flow {
                        width: parent.width
                        spacing: 10
                        Repeater {
                            model: choice.modelData.options.length > 0 ? choice.modelData.options : [qsTr("No"), qsTr("Yes")]
                            Answer {
                                required property string modelData
                                required property int index
                                objectName: `choice-${choice.index}-${index}`
                                text: modelData
                                checked: question.chosen[choice.index] === index
                                onClicked: question.choose(choice.index, index)
                            }
                        }
                    }
                }
            }
        }
    }

    // In the margin, so that the text does not become longer by it.
    ScrollBar {
        id: bar
        x: question.pixels.snap(parent.width - width)
        y: scroll.y
        height: scroll.height
        visible: most > 0
        flickable: scroll
        pixels: question.pixels
    }

    Label {
        id: note
        objectName: "note"
        x: 18
        y: question.pixels.snap(allow.y - height - 14)
        width: parent.width - 36
        // As high with each of them, so that no button moves.
        height: question.pixels.snap(Math.max(waiting.implicitHeight, answering.implicitHeight, still.implicitHeight))
        wrapMode: Text.Wrap
        color: Theme.dim
        text: guard.refused ? still.text : guard.open ? answering.text : waiting.text
    }
    component Note: Label { width: note.width; visible: false; wrapMode: Text.Wrap }
    Note {
        id: waiting
        text: qsTr("Keep your hands off the keys and buttons for a second, then answer. Escape leaves without an answer.")
    }
    Note {
        id: still
        text: qsTr("That click did not count. Move the pointer first, or tap somewhere else in the window, and "
            + "then answer.")
    }
    Note {
        id: answering
        text: qsTr("The answer can be kept for good. What is kept is under Permissions in the Control Panel. "
            + "Escape leaves without an answer.")
    }

    Answer {
        id: deny
        objectName: "deny"
        x: question.pixels.snap(allow.x - width - 14)
        y: allow.y
        text: question.asked.deny
        onClicked: question.give(false)
    }

    Answer {
        id: allow
        objectName: "allow"
        x: question.pixels.snap(parent.width - width - 18)
        y: question.pixels.snap(parent.height - height - 18)
        text: question.asked.allow
        onClicked: question.give(true)
    }

    Guard {
        id: guard
        objectName: "guard"
        hands: hands
        // Another window can lie over the question and leave an answer to be seen, so the first click there only brings
        // this one to the front.
        open: hands.over && Window.active
        onAbandoned: question.abandoned()
    }
}
