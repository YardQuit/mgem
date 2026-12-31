// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*!
    One of several things to choose from, of which one is chosen, beside the others in the same row or grid. What it
    looks like is put in it. Tab goes to the chosen one and then out of the row; the arrows go from one to another,
    and Space or Return chooses.
*/
Lined {
    id: choice

    // The ones with a ring mark the keyboard with that.
    lined: false

    /*! What the choice is called, for screen readers. */
    property string name
    /*! What is chosen with it, where the same choices are there for several things. */
    property string purpose
    property bool chosen: false
    /*! Radius of a ring at the edge, which marks the chosen one and the one with the keyboard, or 0 for none. */
    property real ringRadius: 0

    signal clicked

    readonly property var others: Array.from(parent?.children ?? []).filter(item => item instanceof Choice)
    readonly property Item stop: others.find(item => item.activeFocus) ?? others.find(item => item.chosen)
        ?? others[0] ?? null
    activeFocusOnTab: stop === choice

    Accessible.role: Accessible.RadioButton
    Accessible.name: purpose ? purpose + ": " + name : name
    Accessible.checked: chosen
    Accessible.onPressAction: clicked()

    // Gives the keyboard to the choice that is so many further, if there is one.
    function go(steps: int) {
        others[others.indexOf(choice) + steps]?.forceActiveFocus();
    }

    Keys.onPressed: event => {
        const across = Math.max(1, others.filter(item => item.y === y).length);
        const steps = { [Qt.Key_Left]: -1, [Qt.Key_Right]: 1, [Qt.Key_Up]: -across, [Qt.Key_Down]: across }[event.key];
        const chooses = [Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter].includes(event.key);
        event.accepted = chooses || steps !== undefined;
        if (chooses)
            clicked();
        else if (steps)
            go(steps);
    }

    Rectangle {
        id: ring
        objectName: "ring"

        readonly property bool focused: choice.activeFocus

        anchors.fill: parent
        visible: choice.ringRadius > 0 && (choice.chosen || focused)
        radius: choice.ringRadius
        color: "transparent"
        border.width: choice.pixels.line * (choice.chosen && !focused ? 2 : 1)
        border.color: choice.chosen ? Theme.ink : Theme.dim

        // The chosen one with the keyboard has two thin rings in place of a thick one.
        Rectangle {
            anchors.fill: parent
            anchors.margins: 2 * choice.pixels.line
            visible: choice.chosen && ring.focused
            radius: ring.radius - anchors.margins
            color: "transparent"
            border.width: choice.pixels.line
            border.color: Theme.ink
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: choice.clicked()
    }
}
