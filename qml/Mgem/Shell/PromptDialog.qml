// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! The window that asks for a password before something is done for the whole computer. */
Item {
    id: dialog

    /*!
        What is to be done, in the words of polkit. All of it can be read: where it is too long for the screen it is
        scrolled, and a line says that there is more.
    */
    property string message
    onMessageChanged: bar.moveTo(0)
    /*! The height there is for the window. */
    property real most: Infinity
    /*! The name polkit has for it, such as org.freedesktop.udisks2.filesystem-mount. */
    property string action
    /*! Whose password is asked for. */
    property string person
    /*! Whether somebody else could be asked instead. */
    property bool others: false
    /*! What is asked, such as "Password:". */
    property string question
    /*! What is to be said, such as that the password was wrong. */
    property string notice
    /*! What is typed. */
    property alias typed: box.text
    /*! Whether dots are shown in place of what is typed. */
    property alias secret: box.secret
    /*! Whether an answer is waited for. */
    property bool ready: true
    property real ratio: 1

    /*! What is typed is the answer. */
    signal accepted
    /*! It is not to be done. */
    signal cancelled
    /*! Somebody else is to be asked. */
    signal personRequested
    /*! Something was typed while no answer is waited for. */
    signal unheard

    implicitWidth: frame.pixels.snap(Theme.fontSize * 32)
    implicitHeight: frame.pixels.snap(passage.height + bare)
    // All but the message: the frame, the margins and what is below.
    readonly property real bare: column.implicitHeight + column.spacing + Theme.fontSize + 14 + 40

    // Escape works also while the answer is checked.
    onReadyChanged: {
        box.held = 0;
        ready ? box.takeFocus() : dialog.forceActiveFocus();
    }
    Component.onCompleted: ready ? box.takeFocus() : dialog.forceActiveFocus()
    Keys.onEscapePressed: cancelled()
    Keys.onUpPressed: bar.step(-1)
    Keys.onDownPressed: bar.step(1)
    Keys.onPressed: event => {
        const turned = PageKeys.way(event.key, event.modifiers);
        if (turned !== 0)
            bar.page(turned);
        if (!ready && event.text !== "" && !event.isAutoRepeat)
            unheard();
    }

    Frame {
        id: frame
        anchors.fill: parent
        form: Frame.Accessory
        title: qsTr("Password")
        ratio: dialog.ratio
        onCloseRequested: dialog.cancelled()

        Item {
            id: passage
            readonly property real room: dialog.most - dialog.bare
            readonly property bool scrolled: words.implicitHeight > room
            x: column.x
            y: 18
            width: column.width
            height: scrolled ? room : words.implicitHeight

            Flickable {
                id: scroll
                objectName: "scroll"
                width: parent.width
                // Whole lines, of which there is always one.
                readonly property real line: words.implicitHeight / words.lineCount
                height: !passage.scrolled ? parent.height
                    : Math.max(1, Math.floor((parent.height - further.height - 6) / line)) * line
                contentHeight: words.implicitHeight
                clip: passage.scrolled
                boundsBehavior: Flickable.StopAtBounds
                Label {
                    id: words
                    objectName: "message"
                    width: parent.width
                    text: dialog.message
                    wrapMode: Text.Wrap
                }
            }
            // In the margin, so that the text does not become longer by it.
            ScrollBar {
                id: bar
                x: parent.width + 2
                height: scroll.height
                visible: passage.scrolled
                flickable: scroll
                stepLength: Theme.fontSize * 2
                pixels: frame.pixels
            }
            Label {
                id: further
                objectName: "further"
                y: scroll.height + 6
                width: parent.width
                visible: passage.scrolled
                readonly property bool more: scroll.contentY < scroll.contentHeight - scroll.height - 1
                text: more ? qsTr("There is more to read: Page Down.") : qsTr("This is the end. The beginning: Page Up.")
                elide: Text.ElideRight
                font.weight: Font.DemiBold
            }
        }

        Column {
            id: column
            x: 20
            y: passage.y + passage.height + spacing
            width: parent.width - 40
            // On a low screen the message needs the room.
            spacing: dialog.most < Theme.fontSize * 40 ? 6 : 12

            Label {
                objectName: "action"
                width: parent.width
                text: dialog.action
                color: Theme.dim
                elide: Text.ElideMiddle
            }
            Row {
                width: parent.width
                spacing: 12
                Label {
                    objectName: "person"
                    width: parent.width - (other.visible ? other.width + 12 : 0)
                    height: other.height
                    verticalAlignment: Text.AlignVCenter
                    text: dialog.person
                    elide: Text.ElideRight
                    clip: true
                    font.weight: Font.DemiBold
                }
                Button {
                    id: other
                    objectName: "other"
                    visible: dialog.others
                    text: qsTr("Somebody else")
                    pixels: frame.pixels
                    onClicked: dialog.personRequested()
                }
            }
            Label {
                objectName: "question"
                width: parent.width
                visible: text !== ""
                text: dialog.question
                elide: Text.ElideRight
            }
            TextBox {
                id: box
                objectName: "answer"
                width: parent.width
                label: dialog.question || qsTr("Password")
                secret: true
                enabled: dialog.ready
                pixels: frame.pixels
                onAccepted: dialog.accepted()

                // The key that was pressed last. One that is held since before an answer was waited for repeats, and
                // is not typed here.
                property int held: 0
                onKeyPressed: event => {
                    if (!event.isAutoRepeat)
                        held = event.key;
                    else if (event.key !== held)
                        event.accepted = true;
                }
            }
            // Its place is kept, so that nothing moves when there is something to say.
            Label {
                objectName: "notice"
                width: parent.width
                height: Theme.fontSize * 2.8
                verticalAlignment: Text.AlignVCenter
                text: dialog.notice
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                maximumLineCount: 2
            }
            Item {
                width: parent.width
                height: ok.height + 4
                Button {
                    objectName: "cancel"
                    x: ok.x - width - 14
                    text: qsTr("Cancel")
                    pixels: frame.pixels
                    onClicked: dialog.cancelled()
                }
                Button {
                    id: ok
                    objectName: "ok"
                    x: frame.pixels.snap(parent.width - width - 3)
                    text: qsTr("Allow")
                    primary: true
                    enabled: dialog.ready
                    pixels: frame.pixels
                    onClicked: dialog.accepted()
                }
            }
        }
    }
}
