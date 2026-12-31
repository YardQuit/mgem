// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! A box to type one line of text in. */
Item {
    id: box

    property alias text: input.text
    /*! Whether dots are shown in place of the text. It cannot be copied then, and what was deleted does not come back. */
    property bool secret: false
    /*! Whether something can be pasted. A password is typed, but a key is too long for that. */
    property bool pasting: !secret
    /*! Whether the box has the keyboard. */
    readonly property alias typing: input.activeFocus
    /*! What an input method or a dead key has begun and not yet put in the text. */
    readonly property alias composing: input.preeditText
    /*! Whether the cursor is shown. It comes back when the box takes the keyboard anew. */
    property alias caret: input.cursorVisible
    /*! What is typed here, for screen readers. */
    property string label
    /*! What stands in the box while it is empty. */
    property string hint
    /*! The pixels of the screen the box is on. */
    property PixelGrid pixels: PixelGrid {}

    /*! The text was changed by typing. */
    signal edited
    /*! Return was pressed. */
    signal accepted
    /*! A key was pressed. With \c accepted set on \a event, the box does nothing with it. */
    signal keyPressed(event: var)

    /*! Takes the keyboard. */
    function takeFocus() {
        input.forceActiveFocus();
    }

    /*! Empties the box, also of what was begun with an input method. */
    function clear() {
        input.clear();
    }

    /*! Selects the first \a count letters. */
    function select(count: int) {
        input.select(0, Math.min(count, input.length));
    }

    implicitWidth: 200
    implicitHeight: pixels.snap(Theme.fontSize + 16)

    Rectangle {
        objectName: "line"
        anchors.fill: parent
        color: Theme.paper
        border.width: box.pixels.line
        border.color: box.enabled ? Theme.ink : Theme.dim
    }

    Label {
        objectName: "hint"
        x: input.x
        y: box.pixels.snap((parent.height - height) / 2)
        width: input.width
        visible: box.text === ""
        text: box.hint
        elide: Text.ElideRight
        color: Theme.dim
    }

    TextInput {
        id: input
        objectName: "input"
        x: 10
        width: parent.width - 20
        height: parent.height
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        activeFocusOnTab: true
        cursorDelegate: Caret { field: input }
        selectByMouse: !box.secret
        echoMode: box.secret ? TextInput.Password : TextInput.Normal
        passwordCharacter: "\u2022"
        inputMethodHints: box.secret ? Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase : Qt.ImhNone
        color: box.enabled ? Theme.ink : Theme.dim
        selectionColor: Theme.ink
        selectedTextColor: Theme.paper
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        Accessible.role: Accessible.EditableText
        Accessible.name: box.label
        Accessible.passwordEdit: box.secret
        Keys.onPressed: event => {
            event.accepted = false;
            box.keyPressed(event);
            if (!event.accepted)
                event.accepted = !box.pasting && event.matches(StandardKey.Paste)
                    || box.secret && (event.matches(StandardKey.Undo) || event.matches(StandardKey.Redo));
        }
        // Setting the text forgets what was deleted, but only when it is another one.
        onEchoModeChanged: {
            if (!canUndo && !canRedo)
                return;
            const kept = text;
            text = kept + " ";
            text = kept;
        }
        onTextEdited: box.edited()
        onAccepted: box.accepted()

        // The middle button pastes too.
        MouseArea {
            anchors.fill: parent
            enabled: !box.pasting
            acceptedButtons: Qt.MiddleButton
        }
    }
}
