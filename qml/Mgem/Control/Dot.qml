// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A colour to choose, as a round patch. A ring around it marks the chosen one. */
Item {
    id: dot

    /*! What the colour is called, for screen readers. */
    property string name
    property color colour
    property bool chosen: false
    property PixelGrid pixels: PixelGrid {}

    signal clicked

    implicitWidth: pixels.snap(Theme.fontSize + 14)
    implicitHeight: implicitWidth
    activeFocusOnTab: true

    Accessible.role: Accessible.RadioButton
    Accessible.name: name
    Accessible.checked: chosen
    Accessible.onPressAction: clicked()

    Keys.onPressed: event => {
        if (![Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter].includes(event.key))
            return;
        event.accepted = true;
        clicked();
    }

    Rectangle {
        anchors.fill: parent
        visible: dot.chosen || dot.activeFocus
        radius: width / 2
        color: "transparent"
        border.width: dot.pixels.line * (dot.chosen ? 2 : 1)
        border.color: dot.chosen ? Theme.ink : Theme.dim
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: dot.pixels.snap(4)
        radius: width / 2
        color: dot.colour
        border.width: dot.pixels.line
        border.color: Theme.ink

        // One that lets everything through is crossed out, or it would look like white.
        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: dot.pixels.line
            visible: dot.colour.a === 0
            rotation: -45
            antialiasing: true
            color: Theme.ink
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: dot.clicked()
    }
}
