// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    A small window with a text and up to three buttons, and a box to type in when it asks for
    a name. Return gives the answer, unless \l returnAnswers is off; Escape and the close box do not. It waits half a
    second with that and with the other answer, so that a key or a click that was meant for something else gives
    neither. A text that does not fit on the screen scrolls, so put first what has to be seen.
*/
FrameWindow {
    id: question

    property string text
    /*! Text of the button that gives the answer. */
    property string answer: qsTr("OK")
    /*! Whether there is a button to cancel. */
    property bool cancellable: true
    /*! Text of that button. */
    property alias back: cancel.text

    /*! Text of a button for another answer, or empty for none. */
    property string other: ""

    /*! Whether Return gives the answer. Without it the button for it is pressed, or gets the keyboard by Tab. */
    property bool returnAnswers: true

    /*! Whether this is a question to stop at: Return cancels then, wherever the keyboard is, and only a click or Space
        gives the answer. The half second begins anew each time that the window gets the keyboard. */
    property bool careful: false

    /*! Whether something is to be typed. */
    property bool typing: false
    /*! What is in the box. */
    property alias entry: box.text
    /*! Whether dots are shown in place of what is typed. */
    property alias secret: box.secret

    /*! Returns whether an answer can be taken as it is. The window stays open while it cannot. */
    property var takes: () => true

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

    function give(answer: var) {
        if (!takes())
            return;
        visible = false;
        answer();
    }

    // Whether it has not had the keyboard since it was shown. Until then it may not be on the screen yet.
    property bool coming: false

    onVisibleChanged: {
        coming = visible;
        scroll.contentY = 0;
        if (visible && !typing) {
            pause.restart();
            // A button that was used the last time would take Return.
            scroll.forceActiveFocus();
        }
    }

    Timer { id: pause; interval: 500 }

    visible: false
    form: Frame.Accessory
    implicitWidth: pixels.snap(Theme.fontSize * 30)
    // All but the text.
    readonly property real rest: ok.height + Theme.fontSize + 14 + 58 + (typing ? box.height + 14 : 0)
    // A window is a whole number of units high. One that is cut short of the text by a fraction would scroll.
    implicitHeight: Math.min(Math.ceil(message.implicitHeight + rest), pixels.snap((screen?.height ?? Infinity) * 0.8))
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    onCloseRequested: visible = false
    paged: scroll
    // Closed from outside, such as by a key of the desktop.
    onClosed: visible = false

    Shortcut { sequences: [StandardKey.Cancel]; onActivated: question.visible = false }
    Shortcut {
        sequences: ["Return", "Enter"]
        autoRepeat: false
        enabled: question.visible && question.returnAnswers && !question.careful && ok.enabled
            && !cancel.activeFocus && !another.activeFocus
        onActivated: question.give(question.answered)
    }

    Shortcut {
        sequences: ["Return", "Enter"]
        autoRepeat: false
        enabled: question.visible && question.careful && !pause.running
        onActivated: question.visible = false
    }

    Shortcut { sequence: "Up"; onActivated: bar.step(-1) }
    Shortcut { sequence: "Down"; onActivated: bar.step(1) }

    Flickable {
        id: scroll
        x: 18
        y: 18
        width: parent.width - 36
        height: Math.min(message.implicitHeight, question.height - question.rest)
        contentHeight: message.implicitHeight
        clip: bar.most > 0
        boundsBehavior: Flickable.StopAtBounds

        Window.onActiveChanged: {
            if (!Window.active)
                return;
            if (question.careful || question.coming && !question.typing)
                pause.restart();
            question.coming = false;
        }

        Label {
            id: message
            width: parent.width
            text: question.text
            wrapMode: Text.Wrap
            Accessible.role: Accessible.StaticText
            Accessible.name: text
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

    TextBox {
        id: box
        objectName: "entry"
        x: 18
        y: question.pixels.snap(scroll.y + scroll.height + 14)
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
        primary: question.careful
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
        enabled: !pause.running
        pixels: question.pixels
        onClicked: question.give(question.othered)
    }

    Button {
        id: ok
        x: question.pixels.snap(parent.width - width - 21)
        y: question.pixels.snap(parent.height - height - 18)
        text: question.answer
        primary: question.returnAnswers && !question.careful
        enabled: !pause.running && (!question.typing || question.entry.trim() !== "")
        pixels: question.pixels
        onClicked: question.give(question.answered)
    }
}
