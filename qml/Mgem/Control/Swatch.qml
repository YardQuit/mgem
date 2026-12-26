// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A theme to choose: its desk colour over its name. */
Item {
    id: swatch

    property string name
    property color desk
    property bool chosen: false
    property PixelGrid pixels: PixelGrid {}

    signal clicked

    implicitHeight: pixels.snap(Theme.fontSize + 44)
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
        radius: 7
        color: swatch.chosen ? Theme.ink : Theme.paper
    }

    Rectangle {
        width: parent.width
        height: swatch.pixels.snap(34)
        topLeftRadius: 7
        topRightRadius: 7
        color: swatch.desk
    }

    Label {
        x: swatch.pixels.snap((swatch.width - width) / 2)
        y: swatch.pixels.snap(34 + (swatch.height - 34 - height) / 2)
        width: Math.min(implicitWidth, swatch.width - 10)
        text: swatch.name
        elide: Text.ElideRight
        color: swatch.chosen ? Theme.paper : Theme.ink
        font.underline: swatch.activeFocus
    }

    Rectangle {
        anchors.fill: parent
        radius: 7
        color: "transparent"
        border.width: swatch.pixels.line
        border.color: Theme.ink
    }

    MouseArea {
        anchors.fill: parent
        onClicked: swatch.clicked()
    }
}
