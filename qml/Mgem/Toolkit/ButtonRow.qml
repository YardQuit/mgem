// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

/*!
    The buttons at the foot of what a window has in it: in one line at the right, or in more from the left where they do
    not fit in one.
*/
Flow {
    id: buttons

    /*! The buttons, each with its \c name, its \c id, and whether it is \c primary or \c off. One that is
        \c held waits for hold() as the primary one does. */
    property var actions: []
    /*! The height of one line of them. */
    readonly property real line: pixels.snap(Theme.fontSize + 14)
    property PixelGrid pixels: PixelGrid {}

    /*! A button was pressed, or the primary one was asked for with answer(). */
    signal acted(id: string)

    /*! Presses the primary button, for Return. */
    function answer() {
        const first = actions.find(action => action.primary && !action.off);
        if (first && !pause.running)
            acted(first.id);
    }

    /*! Lets the primary button do nothing for half a second. */
    function hold() {
        pause.restart();
    }

    Timer { id: pause; interval: 500 }

    readonly property real whole: Array.from(children).reduce((sum, item) => sum + (item.width > 0 ? item.width + spacing : 0),
        -spacing)
    x: pixels.snap(parent.width - 21 - width)
    y: pixels.snap(parent.height - 16 - height)
    width: Math.min(Math.ceil(whole) + 1, parent.width - 39)
    height: Math.max(line, childrenRect.height)
    spacing: 14

    Repeater {
        model: buttons.actions
        Button {
            required property var modelData
            objectName: "act-" + modelData.id
            text: modelData.name
            primary: modelData.primary ?? false
            enabled: !(modelData.off ?? false) && !(pause.running && (primary || (modelData.held ?? false)))
            pixels: buttons.pixels
            onClicked: buttons.acted(modelData.id)
        }
    }
}
