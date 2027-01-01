// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Mgem.Capture
import Mgem.Toolkit

/*!
    Asks what a program may see: a screen, a window or a part of a screen. It comes by itself, as PermissionQuestion
    does, and has the same guard: nothing counts until the hands have been still while the window is in use. Nothing is
    chosen at first, and only the button "Share" shares. Return does nothing.
*/
FrameWindow {
    id: question

    /*! What is asked, as question.go of mgem-share-portal has it. */
    required property var asked
    /*!
        Returns what is known of the program with the class of a window: its \c name, and \c icon and \c picture as Icon
        has them, or null.
    */
    property var programOf: windowClass => null
    /*! The part that was drawn, with the name of its \c screen and its place in pixels, \c part, or null. */
    property var part: null
    /*! Whether the person has chosen that the keyboard goes to the window under the pointer. */
    property alias keyboardFollows: guard.keyboardFollows

    /*! What is chosen now: an object with a \c screen, with \c part too, or with a \c window. Null for nothing. */
    readonly property var choice: kind === "part" ? part : !marked ? null
        : kind === "screen" ? { screen: marked.name } : { window: marked.address }

    /*! The \a choice is to be shared, and with \a again the next time without a question. */
    signal shared(choice: var, again: bool)
    /*! A part is to be drawn on the screens. */
    signal partWanted
    /*! Nothing is to be shared. */
    signal abandoned

    // What is offered to choose from: "screen", "window" or "part".
    property string kind: asked.wantsScreens ? "screen" : "window"
    readonly property var tiles: kind === "screen" ? asked.screens : kind === "window" ? asked.windows : []
    readonly property var marked: tiles[grid.currentIndex] ?? null
    property bool again: false

    function offer(other: string) {
        kind = other;
        grid.currentIndex = -1;
    }

    function share() {
        // Also when a program for people who cannot see the screen presses the button.
        if (guard.open && choice)
            shared(choice, again && nextTime.enabled);
    }

    onPartChanged: if (part) offer("part")

    title: qsTr("Share the screen")
    visible: false
    form: Frame.Accessory
    implicitWidth: pixels.snap(Math.min(room.width, Theme.fontSize * 51))
    // Low enough for hyprland/permission.lua to find a place where the pointer is not on the buttons.
    implicitHeight: pixels.snap(Math.min(room.height - 100, Theme.fontSize * 38))
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    paged: grid
    onCloseRequested: abandoned()
    onClosed: abandoned()
    onVisibleChanged: {
        if (visible) {
            hands.anew();
            words.forceActiveFocus();
        }
    }

    Shortcut { sequences: [StandardKey.Cancel]; onActivated: question.abandoned() }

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

    component Rule: Rectangle { width: parent.width; height: question.pixels.line; color: Theme.ink }

    Label {
        id: words
        objectName: "asker"
        x: 18
        y: 16
        width: parent.width - 36
        wrapMode: Text.Wrap
        Keys.forwardTo: [noReturn, guard]
        text: (question.asked.named ? qsTr("%1 wants to see what is on your screen.").arg(question.asked.asker)
            : qsTr("A program that does not say which one it is wants to see what is on your screen. Its file is "
                + "called %1.").arg(question.asked.asker))
            + " " + qsTr("It sees what you choose here until the sharing is ended.")
    }

    Row {
        id: kinds
        x: 18
        y: question.pixels.snap(words.y + words.height + 14)
        spacing: 10

        Repeater {
            model: [{ id: "screen", name: qsTr("Screen"), there: question.asked.wantsScreens },
                { id: "window", name: qsTr("Window"), there: question.asked.wantsWindows },
                { id: "part", name: qsTr("Part of a screen..."), there: true }].filter(kind => kind.there)
            Answer {
                required property var modelData
                objectName: "kind-" + modelData.id
                text: modelData.name
                checked: question.kind === modelData.id
                onClicked: {
                    if (modelData.id === "part") {
                        // Who leaves the drawing finds nothing marked from before.
                        grid.currentIndex = -1;
                        question.partWanted();
                    } else
                        question.offer(modelData.id);
                }
            }
        }
    }

    Rule { id: above; y: question.pixels.snap(kinds.y + kinds.height + 16) }

    GridView {
        id: grid
        objectName: "tiles"
        readonly property int columns: question.kind === "screen" ? Math.max(1, Math.min(3, count))
            : Math.max(2, Math.floor(width / (Theme.fontSize * 10)))
        // The scroll bar has its place beside it, seen or not.
        x: bar.width
        y: above.y + 7
        width: parent.width - 2 * bar.width
        height: below.y - y - 6
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cellWidth: Math.floor(width / columns)
        // On a low screen there is more than can be seen at once.
        cellHeight: Math.max(Theme.fontSize * 11,
            question.kind === "screen" ? Math.min(height, cellWidth * 0.7 + Theme.fontSize * 3) : 0)
        currentIndex: -1
        activeFocusOnTab: count > 0
        keyNavigationEnabled: true
        model: question.tiles
        Keys.forwardTo: [noReturn, guard]
        Accessible.role: Accessible.List
        Accessible.name: question.kind === "screen" ? qsTr("Screens") : qsTr("Windows")

        delegate: SharedTile {
            id: tile
            required property var modelData
            required property int index
            readonly property var program: address ? question.programOf(modelData.class) : null
            objectName: "tile" + index
            width: grid.cellWidth
            height: grid.cellHeight
            pixels: question.pixels
            screenName: modelData.name ?? ""
            address: modelData.address ?? ""
            name: screenName ? modelData.label : modelData.title || modelData.class
            detail: screenName ? (modelData.label === screenName ? "" : screenName) : program?.name ?? modelData.class
            icon: screenName ? "video-display" : program?.icon ?? "application-x-executable"
            iconPicture: program?.picture ?? ""
            marked: GridView.isCurrentItem
            onClicked: {
                grid.forceActiveFocus();
                grid.currentIndex = index;
            }
        }
    }

    ScrollBar {
        id: bar
        x: question.pixels.snap(parent.width - width)
        y: grid.y
        height: grid.height
        visible: most > 0
        flickable: grid
        pixels: question.pixels
    }

    Label {
        objectName: "nothing"
        x: 18
        y: grid.y
        width: parent.width - 36
        height: grid.height
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
        visible: grid.count === 0
        text: question.kind === "window" ? qsTr("No window is open that can be shared.")
            : question.part ? qsTr("The part of %1 that you have drawn, %2 x %3.").arg(question.part.screen)
                .arg(question.part.part[2]).arg(question.part.part[3]) : ""
    }

    Rule {
        id: below
        y: question.pixels.snap((nextTime.visible ? nextTime.y : note.y) - 14)
    }

    Lined {
        id: nextTime
        objectName: "again"
        x: 18
        y: question.pixels.snap(note.y - height - 10)
        width: box.width + 10 + againText.implicitWidth
        height: question.pixels.snap(Theme.fontSize + 10)
        visible: question.asked.again
        enabled: question.kind === "screen" && question.marked !== null
        opacity: enabled && guard.open ? 1 : 0.5
        activeFocusOnTab: true
        pixels: question.pixels
        Keys.forwardTo: [noReturn, guard]
        Keys.onSpacePressed: event => {
            if (!event.isAutoRepeat)
                question.again = !question.again;
        }
        Accessible.role: Accessible.CheckBox
        Accessible.name: againText.text
        Accessible.checkable: true
        Accessible.checked: question.again && enabled

        Rectangle {
            id: box
            y: question.pixels.snap((parent.height - height) / 2)
            width: 18
            height: 18
            radius: 4
            color: Theme.paper
            border.width: question.pixels.line
            border.color: Theme.ink
            Shape {
                anchors.fill: parent
                visible: question.again && nextTime.enabled
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: Theme.ink
                    strokeWidth: 2
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    PathSvg { path: "M4.5 9.5L7.5 12.5L13.5 5.5" }
                }
            }
        }
        Label {
            id: againText
            x: box.width + 10
            height: parent.height
            verticalAlignment: Text.AlignVCenter
            text: question.kind === "screen" ? qsTr("Next time, share this screen without asking")
                : qsTr("Next time without asking: only for a whole screen")
        }
        MouseArea {
            anchors.fill: parent
            onClicked: question.again = !question.again
        }
    }

    Label {
        id: note
        objectName: "note"
        x: 18
        y: question.pixels.snap(share.y - height - 12)
        width: parent.width - 36
        // As high with each of them, so that no button moves.
        height: question.pixels.snap(Math.max(waiting.implicitHeight, still.implicitHeight, unseen.implicitHeight))
        wrapMode: Text.Wrap
        color: Theme.dim
        text: guard.refused ? still.text : !guard.open ? waiting.text : question.kind === "window" ? unseen.text
            : qsTr("Escape leaves without sharing anything.")
    }
    component Note: Label { width: note.width; visible: false; wrapMode: Text.Wrap }
    Note {
        id: waiting
        text: qsTr("Keep your hands off the keys and buttons for a second, then choose. Escape leaves without sharing.")
    }
    Note {
        id: still
        text: qsTr("That click did not count. Move the pointer first, or tap somewhere else in the window, and "
            + "then choose.")
    }
    Note {
        id: unseen
        text: qsTr("The program sees a window stand still while you do not see it yourself, as on another workspace.")
    }

    Answer {
        id: cancel
        objectName: "cancel"
        x: question.pixels.snap(share.x - width - 14)
        y: share.y
        text: qsTr("Cancel")
        onClicked: question.abandoned()
    }

    Answer {
        id: share
        objectName: "share"
        x: question.pixels.snap(parent.width - width - 18)
        y: question.pixels.snap(parent.height - height - 18)
        text: qsTr("Share")
        enabled: question.choice !== null
        onClicked: question.share()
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
