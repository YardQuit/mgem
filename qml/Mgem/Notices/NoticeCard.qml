// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "NoticeRules.js" as Rules

/*! A notice on the screen. It says what was asked for. */
Rectangle {
    id: card

    /*! What it shows, as NoticeRules.notice returns it. */
    required property var notice
    property PixelGrid pixels: PixelGrid {}

    /*! The action at this \a place was chosen. */
    signal acted(place: int)
    /*! The notice itself was clicked. */
    signal clicked
    /*! It was put away. */
    signal closed

    readonly property real edge: pixels.snap(14)
    readonly property real textLeft: pixels.snap(icon.x + icon.width + edge)
    readonly property var buttons: notice.actions.map((action, place) => ({ text: action.text, place: place }))
        .filter(one => one.place !== Rules.defaultOf(notice))

    width: pixels.snap(Theme.fontSize * 26.5)
    height: pixels.snap(words.y + words.height + edge)
    radius: Theme.corner
    color: Theme.paper
    // Twice the line for one that does not go by itself.
    border.width: pixels.line * (notice.critical ? 2 : 1)
    border.color: Theme.ink

    Accessible.role: notice.critical ? Accessible.AlertMessage : Accessible.Notification
    Accessible.name: [from.text, notice.title, notice.text].filter(text => text !== "").join(". ")
    Accessible.onPressAction: clicked()

    MouseArea {
        anchors.fill: parent
        onClicked: card.clicked()
    }

    Icon {
        id: icon
        x: card.edge
        y: card.edge
        size: 32
        ratio: card.pixels.ratio
        name: NoticeLook.drawingOf(card.notice)
        picture: NoticeLook.pictureOf(card.notice)
    }

    Column {
        id: words
        x: card.textLeft
        y: card.pixels.snap(11)
        width: card.width - x - card.edge
        spacing: card.pixels.snap(3)

        Label {
            id: from
            objectName: "from"
            width: parent.width - close.width
            text: NoticeLook.nameOf(card.notice)
            elide: Text.ElideRight
            color: Theme.dim
            font.pixelSize: Theme.smallFontSize
        }
        Label {
            objectName: "title"
            visible: text !== ""
            width: parent.width
            text: card.notice.title
            font.bold: true
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Label {
            objectName: "text"
            visible: text !== ""
            width: parent.width
            text: card.notice.text
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
        }
        Item { width: 1; height: card.pixels.snap(3); visible: card.buttons.length > 0 }
        Flow {
            width: parent.width
            visible: card.buttons.length > 0
            spacing: 8
            Repeater {
                model: card.buttons
                Button {
                    required property var modelData
                    objectName: "action" + modelData.place
                    width: Math.min(implicitWidth, words.width)
                    text: modelData.text
                    pixels: card.pixels
                    onClicked: card.acted(modelData.place)
                }
            }
        }
    }

    MarkButton {
        id: close
        objectName: "close"
        x: card.pixels.snap(card.width - width - 5)
        y: card.pixels.snap(5)
        width: 24
        height: 24
        mark: "close"
        label: qsTr("Put away")
        pixels: card.pixels
        onClicked: card.closed()
    }
}
