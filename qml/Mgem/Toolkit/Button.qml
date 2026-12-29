// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    A button with a text. It is pressed with the mouse, or with Space or Return
    when it has the keyboard; its text is then underlined.
*/
Item {
    id: button

    property string text
    /*! The answer Return gives in a dialog. It has a second line around it. */
    property bool primary: false
    /*! Shown as chosen, for a button that stands for a setting. */
    property bool checked: false
    /*! The pixels of the screen the button is on. */
    property PixelGrid pixels: PixelGrid {}
    property string fontFamily: Theme.fontFamily
    property int fontSize: Theme.fontSize

    /*! The button was pressed and let go. */
    signal clicked

    readonly property bool down: area.pressed && area.containsMouse
    readonly property bool inverted: down !== checked
    readonly property color line: enabled ? Theme.ink : Theme.dim

    implicitWidth: pixels.snap(Math.ceil(name.implicitWidth) + 26)
    implicitHeight: pixels.snap(fontSize + 14)
    activeFocusOnTab: true

    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.checkable: checked
    Accessible.checked: checked
    Accessible.onPressAction: clicked()

    Keys.onPressed: event => {
        if (![Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter].includes(event.key))
            return;
        event.accepted = true;
        if (!event.isAutoRepeat)
            clicked();
    }

    Rectangle {
        objectName: "ring"
        anchors.fill: parent
        anchors.margins: -button.pixels.snap(3)
        visible: button.primary
        radius: face.radius + button.pixels.snap(3)
        color: "transparent"
        border.width: button.pixels.line
        border.color: button.line
    }

    Rectangle {
        id: face
        objectName: "face"
        anchors.fill: parent
        radius: 6
        color: button.inverted ? button.line : Theme.paper
        border.width: button.pixels.line
        border.color: button.line
    }

    Label {
        id: name
        x: button.pixels.snap((button.width - width) / 2)
        y: button.pixels.snap((button.height - height) / 2)
        width: Math.min(implicitWidth, button.width - 8)
        text: button.text
        elide: Text.ElideRight
        color: button.inverted ? Theme.paper : button.line
        font.family: button.fontFamily
        font.pixelSize: button.fontSize
        font.underline: button.activeFocus
    }

    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: button.clicked()
    }
}
