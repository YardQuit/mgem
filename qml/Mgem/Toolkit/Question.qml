// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    A small window with a text and up to three buttons, and a box to type in when it asks for
    a name. Return gives the answer, Escape and the close box do not.
*/
FrameWindow {
    id: question

    property string text
    /*! Text of the button that gives the answer. */
    property string answer: qsTr("OK")
    /*! Whether there is a button to cancel. */
    property bool cancellable: true

    /*! Text of a button for another answer, or empty for none. */
    property string other: ""

    /*! Whether the answer waits half a second, so that a key that was meant for something else does not give it. */
    property bool pausing: false

    /*! Whether something is to be typed. */
    property bool typing: false
    /*! What is in the box. */
    property alias entry: box.text
    /*! Whether dots are shown in place of what is typed. */
    property alias secret: box.secret

    signal answered
    /*! The \l other answer was given. */
    signal othered

    /*! Shows the window with \a text in the box, of which the first \a selected letters are selected. */
    function askFor(text: string, selected: int) {
        entry = text;
        visible = true;
        box.takeFocus();
        box.select(selected);
    }

    function give() {
        visible = false;
        answered();
    }

    onVisibleChanged: if (visible && pausing) pause.restart()

    Timer { id: pause; interval: 500 }

    visible: false
    form: Frame.Accessory
    implicitWidth: pixels.snap(Theme.fontSize * 30)
    implicitHeight: message.implicitHeight + ok.height + Theme.fontSize + 14 + 58
        + (typing ? box.height + 14 : 0)
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    onCloseRequested: visible = false
    // Closed from outside, such as by a key of the desktop.
    onClosed: visible = false

    Shortcut { sequences: [StandardKey.Cancel]; onActivated: question.visible = false }
    Shortcut {
        sequences: ["Return", "Enter"]
        enabled: ok.enabled && !cancel.activeFocus && !another.activeFocus
        onActivated: question.give()
    }

    Label {
        id: message
        x: 18
        y: 18
        width: parent.width - 36
        text: question.text
        wrapMode: Text.Wrap
    }

    TextBox {
        id: box
        objectName: "entry"
        x: 18
        y: question.pixels.snap(message.y + message.height + 14)
        width: parent.width - 36
        visible: question.typing
        label: question.text
        pixels: question.pixels
    }

    Button {
        id: cancel
        x: ok.x - width - 14
        y: ok.y
        visible: question.cancellable
        text: qsTr("Cancel")
        pixels: question.pixels
        onClicked: question.visible = false
    }

    Button {
        id: another
        objectName: "other"
        x: 21
        y: ok.y
        visible: question.other !== ""
        text: question.other
        pixels: question.pixels
        onClicked: {
            question.visible = false;
            question.othered();
        }
    }

    Button {
        id: ok
        x: question.pixels.snap(parent.width - width - 21)
        y: question.pixels.snap(parent.height - height - 18)
        text: question.answer
        primary: true
        enabled: !pause.running && (!question.typing || question.entry.trim() !== "")
        pixels: question.pixels
        onClicked: question.give()
    }
}
