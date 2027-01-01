// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Mgem.Capture
import Mgem.Screenshot
import Mgem.Toolkit

/*!
    Has the person draw a part of a screen on the screens as they stand still. It is shared only later, in the window
    that this was asked for in.
*/
LazyLoader {
    id: part

    /*! Who asks, as the line at the top of the screens says it. */
    property string asker
    property bool keyboardFollows: false

    /*! This \a part was drawn, in pixels, on the screen with this name. */
    signal chosen(screenName: string, part: var)
    /*! None is wanted, or there is no picture of the screens. */
    signal left

    function end(screenName: string, place: var) {
        active = false;
        if (place)
            chosen(screenName, place);
        else
            left();
    }

    component: FrozenScreens {
        id: screens
        // As the other program will see it.
        dimmed: true
        onClosed: part.end("", null)

        readonly property StillHands hands: StillHands {}

        over: PartChooser {
            id: chooser
            readonly property FrozenScreen frozenScreen: parent.frozen
            screenName: frozenScreen.screen.name
            size: frozenScreen.size
            windows: screens.windows
            whole: false
            pixels: PixelGrid { ratio: chooser.frozenScreen.devicePixelRatio }
            Keys.forwardTo: [asking]
            onChosen: place => part.end(screenName, place)
            onAbandoned: part.end("", null)

            Asker {
                id: asking
                readonly property bool seen: chooser.frozenScreen.drawn
                onSeenChanged: hands.anew()
                hands: screens.hands
                pixels: chooser.pixels
                keyboardFollows: part.keyboardFollows
                text: qsTr("Choose the part that %1 is to see. You share it afterwards.").arg(part.asker)
                onAbandoned: part.end("", null)
            }
        }
    }
}
