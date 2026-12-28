// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! A box to type one line of text in. */
Item {
    id: box

    property alias text: input.text
    /*! Whether dots are shown in place of the text. It cannot be copied then, and nothing pasted. */
    property bool secret: false
    /*! Whether the box has the keyboard. */
    readonly property alias typing: input.activeFocus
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

    /*! Takes the keyboard. */
    function takeFocus() {
        input.forceActiveFocus();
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
        Keys.onPressed: event => event.accepted = box.secret && event.matches(StandardKey.Paste)
        onTextEdited: box.edited()
        onAccepted: box.accepted()

        // The middle button pastes too.
        MouseArea {
            anchors.fill: parent
            enabled: box.secret
            acceptedButtons: Qt.MiddleButton
        }
    }
}
