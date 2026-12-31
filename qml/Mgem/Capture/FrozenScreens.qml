// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Mgem.Hyprland

/*!
    All screens as they are at the moment when this is made, but without the dimming of windows, each under what is laid
    over it, until this goes. A screen that is pulled out takes its picture with it, and one that is plugged in
    meanwhile stays as it is.
*/
Scope {
    id: all

    /*! Whether the pointer is in the pictures. */
    property bool pointer: false
    /*! What lies over each of them, as FrozenScreen has it, or null when they are not to be seen. */
    property Component over: null
    /*! Whether the windows stay as dim as they are, where no picture is kept. */
    property bool dimmed: false
    /*! The windows on the screens, as pictures.seen in hyprland/pictures.lua has them. */
    property var windows: []
    /*! The name of the screen in use at that moment. */
    property string used

    /*! There are pictures. */
    signal ready
    /*!
        There are none, or not any longer. \a why is as in PictureRules.read, or "off" when Hyprland gives no picture or
        no screen is left.
    */
    signal closed(why: string)

    property bool shown: false
    // The names of the screens there were at the beginning.
    property var begun: []
    Component.onCompleted: begun = Quickshell.screens.map(screen => screen.name)

    /*! Returns the FrozenScreen with this name, or null. */
    function screen(name: string): FrozenScreen {
        return screens.instances.find(one => one.modelData.name === name) ?? null;
    }

    // The pictures were taken before it is asked whether they may be.
    function look() {
        if (shown || screens.instances.length === 0 || !screens.instances.every(one => one.ready))
            return;
        if (over === null)
            colours.item?.end();
        facts.ask();
    }

    // The windows are dimmed again under what is shown, so that nobody sees them change in between.
    function cover() {
        if (screens.instances.every(one => one.drawn))
            colours.item?.end();
    }

    LazyLoader {
        id: colours
        active: !all.dimmed
        TrueColours {}
    }
    onClosed: colours.item?.end()

    ScreenFacts {
        id: facts
        onTold: found => {
            all.windows = found.windows;
            // Hyprland can name one that has just gone.
            all.used = all.screen(found.screen) ? found.screen : screens.instances[0]?.modelData.name ?? "";
            all.shown = all.over !== null;
            patience.stop();
            all.ready();
        }
        onClosed: why => all.closed(why)
    }

    // Hyprland gives no picture of a screen that is switched off.
    Timer { id: patience; interval: 4000; running: true; onTriggered: all.closed("off") }

    Variants {
        id: screens
        model: Quickshell.screens.filter(screen => all.begun.includes(screen.name))
        onInstancesChanged: {
            if (all.begun.length > 0 && instances.length === 0)
                all.closed("off");
            else if (all.shown) {
                if (!all.screen(all.used))
                    all.used = instances[0].modelData.name;
                // The one that is gone may have been the last that was waited for.
                all.cover();
            }
        }

        FrozenScreen {
            required property ShellScreen modelData
            screen: modelData
            open: all.dimmed || (colours.item?.there ?? false)
            pointer: all.pointer
            over: all.over
            shown: all.shown
            used: modelData.name === all.used
            onReadyChanged: all.look()
            onDrawnChanged: all.cover()
        }
    }
}
