// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*!
    Says which program gets what is chosen, over all that it is chosen with, and lets no key and no button through to
    that until the hands have been still. What it lies on forwards its keys to this. Escape and the right button, which
    give nothing away, leave it at any time.
*/
Item {
    id: asker

    /*! What is asked for, and by whom. */
    required property string text
    /*! Shared by the screens, as there can be one hand on the keyboard and one on the mouse. */
    required property StillHands hands
    property PixelGrid pixels: PixelGrid {}

    /*! It is not wanted. */
    signal abandoned

    // The keys that were let through and are held down still.
    property var through: []

    // Runs for a second after a key that marks something.
    Timer { id: marked; interval: asker.hands.interval }

    anchors.fill: parent

    // By its place on the keyboard, as Shift can change which key it is while it is held.
    function named(event: var): string {
        return "key " + event.nativeScanCode;
    }

    // The keyboard has come. Keys that were let go on another screen are not told of here.
    Window.onActiveChanged: {
        if (Window.active)
            hands.forget("key");
    }

    Keys.onPressed: event => {
        event.accepted = false;
        if (event.key === Qt.Key_Escape)
            return;
        // Nothing is chosen with letters, so those are meant for something else. So is what would take the part right
        // after an arrow: Up and Return repeat a command in a terminal.
        const takes = [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key);
        if (hands.over && !(event.text > " ") && !(takes && marked.running)) {
            if (!takes)
                marked.restart();
            through = through.concat([named(event)]);
            return;
        }
        hands.press(named(event));
        event.accepted = true;
    }
    Keys.onReleased: event => {
        event.accepted = false;
        if (event.isAutoRepeat)
            return;
        // One that was pressed before this came up counts too.
        if (through.includes(named(event)))
            through = through.filter(one => one !== named(event));
        else
            hands.release(named(event));
    }

    MouseArea {
        anchors.fill: parent
        enabled: !asker.hands.over
        acceptedButtons: Qt.AllButtons
        onPressed: event => asker.hands.press("button " + event.button)
        onReleased: event => {
            asker.hands.release("button " + event.button);
            if (event.button === Qt.RightButton)
                asker.abandoned();
        }
        onCanceled: asker.hands.forget("button")
    }

    ScreenNote {
        objectName: "asks"
        x: pixels.snap((parent.width - width) / 2)
        y: pixels.snap(40)
        pixels: asker.pixels
        text: asker.text + "\n" + (asker.hands.over ? qsTr("You can choose now.")
            : qsTr("Keep your hands off the keys and buttons for a second, then choose."))
    }
}
