// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*!
    A small window with a text and one or two buttons. Return gives the answer,
    Escape and the close box do not.
*/
FrameWindow {
    id: question

    property string text
    /*! Text of the button that gives the answer. */
    property string answer: qsTr("OK")
    /*! Whether there is a button to cancel. */
    property bool cancellable: true

    signal answered

    function give() {
        visible = false;
        answered();
    }

    visible: false
    form: Frame.Accessory
    implicitWidth: pixels.snap(Theme.fontSize * 30)
    implicitHeight: message.implicitHeight + ok.height + Theme.fontSize + 14 + 58
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    onCloseRequested: visible = false
    // Closed from outside, such as by a key of the desktop.
    onClosed: visible = false

    Shortcut { sequences: [StandardKey.Cancel]; onActivated: question.visible = false }
    Shortcut {
        sequences: ["Return", "Enter"]
        enabled: !cancel.activeFocus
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
        id: ok
        x: question.pixels.snap(parent.width - width - 21)
        y: question.pixels.snap(parent.height - height - 18)
        text: question.answer
        primary: true
        pixels: question.pixels
        onClicked: question.give()
    }
}
