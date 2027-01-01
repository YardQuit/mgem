// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

/*!
    The buttons at the foot of what a window has in it: in one line at the right, or in more, each ending there, where
    they do not fit in one. The button "Close" of a small window is the last of them, so it is always in the corner.
*/
Flow {
    id: buttons

    /*! The buttons, each with its \c name, its \c id, and whether it is \c primary or \c off. One that is
        \c held waits for hold() as the primary one does. */
    property var actions: []
    /*!
        Closes the window, as Ctrl+W does there, for a button "Close" after the others, or null for no such button.
        Return presses it only where it has the keyboard, never by answer().
    */
    property var closing: null
    /*! Whether that button has the keyboard, for a window that takes Return itself. */
    readonly property bool closeFocused: Array.from(children)
        .some(item => item.objectName === "close" && item.activeFocus)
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

    // Where each line of buttons ends, by its height: a Flow leaves them at the left.
    property var ends: ({})
    onPositioningComplete: ends = Array.from(children).reduce((all, item) => item.width > 0
        ? Object.assign(all, { [item.y]: Math.max(all[item.y] ?? 0, item.x + item.width) }) : all, {})

    readonly property real whole: Array.from(children).reduce((sum, item) => sum + (item.width > 0 ? item.width + spacing : 0),
        -spacing)
    x: pixels.snap(parent.width - 21 - width)
    y: pixels.snap(parent.height - 16 - height)
    width: Math.min(Math.ceil(whole) + 1, parent.width - 39)
    height: Math.max(line, childrenRect.height)
    spacing: 14

    Repeater {
        model: buttons.closing ? buttons.actions.concat({ name: qsTr("Close"), closes: true }) : buttons.actions
        Button {
            id: button
            required property var modelData
            objectName: modelData.closes ? "close" : "act-" + modelData.id
            text: modelData.name
            primary: modelData.primary ?? false
            enabled: !(modelData.off ?? false) && !(pause.running && (primary || (modelData.held ?? false)))
            pixels: buttons.pixels
            transform: Translate {
                readonly property real short: buttons.width - (buttons.ends[button.y] ?? buttons.width)
                x: buttons.whole > buttons.width ? buttons.pixels.snap(short) : 0
            }
            onClicked: modelData.closes ? buttons.closing() : buttons.acted(modelData.id)
        }
    }
}
