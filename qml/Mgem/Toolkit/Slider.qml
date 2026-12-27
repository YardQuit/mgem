// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    Sets a whole number between two limits, with the mouse or the arrow keys. It
    only says what was asked for: bind \l value to the setting that is changed.
*/
Item {
    id: slider

    property int value: 0
    property int from: 0
    property int to: 100
    /*! The value changes by this much at a time. */
    property int step: 1
    /*! What is set, for screen readers. */
    property string label
    /*! The pixels of the screen the slider is on. */
    property PixelGrid pixels: PixelGrid {}
    /*! Shades to show along the slider, for one that sets a colour. */
    property Gradient gradient: null

    /*! Another \a value was asked for. */
    signal moved(value: int)

    readonly property real room: width - knob.width

    function ask(wanted: real) {
        const next = Math.max(from, Math.min(to, from + Math.round((wanted - from) / step) * step));
        if (next !== value)
            moved(next);
    }

    implicitWidth: 200
    implicitHeight: pixels.snap(24)
    activeFocusOnTab: true

    Accessible.role: Accessible.Slider
    Accessible.name: label
    Accessible.focusable: true
    Accessible.onIncreaseAction: ask(value + step)
    Accessible.onDecreaseAction: ask(value - step)

    Keys.onPressed: event => {
        const wanted = {
            [Qt.Key_Left]: value - step, [Qt.Key_Down]: value - step,
            [Qt.Key_Right]: value + step, [Qt.Key_Up]: value + step,
            [Qt.Key_Home]: from, [Qt.Key_End]: to
        }[event.key];
        if (wanted === undefined)
            return;
        event.accepted = true;
        ask(wanted);
    }

    Rectangle {
        y: slider.pixels.snap((slider.height - height) / 2)
        width: slider.width
        height: slider.pixels.snap(slider.gradient ? 12 : 4)
        radius: height / 2
        color: Theme.ink
        gradient: slider.gradient
        opacity: slider.gradient ? 1 : 0.25
        border.width: slider.gradient ? slider.pixels.line : 0
        border.color: Theme.ink
    }

    Rectangle {
        id: knob
        objectName: "knob"
        x: slider.pixels.snap(slider.room * (slider.value - slider.from) / Math.max(1, slider.to - slider.from))
        y: slider.pixels.snap((slider.height - height) / 2)
        width: slider.pixels.snap(18)
        height: width
        radius: width / 2
        color: area.pressed || slider.activeFocus ? Theme.ink : Theme.paper
        border.width: slider.pixels.line
        border.color: slider.enabled ? Theme.ink : Theme.dim
    }

    MouseArea {
        id: area
        // Where the knob was taken hold of, so that it does not jump.
        property real hold: 0

        anchors.fill: parent
        preventStealing: true
        onPressed: mouse => {
            slider.forceActiveFocus();
            const inside = mouse.x - knob.x;
            hold = inside >= 0 && inside <= knob.width ? inside : knob.width / 2;
            follow(mouse.x);
        }
        onPositionChanged: mouse => follow(mouse.x)

        function follow(x: real) {
            slider.ask(slider.from + (x - hold) / slider.room * (slider.to - slider.from));
        }
    }
}
