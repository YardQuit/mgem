// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.System
import "BackgroundRules.js" as Rules

/*!
    The programs that say over D-Bus that they run in the background, by background.py, which says what can be asked
    and what each program has. When that ends or does not answer it is started again, but not for ever. There are no
    programs meanwhile. Whether it still answers is seen each minute.
*/
Scope {
    id: items

    /*! The path of the folder for the pictures. */
    required property string folder
    /*! The programs, as BackgroundRules.programs returns them. */
    property var found: []
    /*! The menu that was asked for last, as BackgroundRules.menu returns it, or null until it is there. */
    property var menu: null

    /*! The program with this \a number was to be activated and has only its menu. */
    signal menuWanted(number: int)

    property int count: 0

    /*! Asks for something, with \a more that it needs. */
    function ask(what: string, more: var) {
        if (!helper.running)
            return;
        if (what === "menu")
            menu = null;
        helper.ask(Object.assign({ id: ++count, do: what }, more));
        if (!patience.running)
            patience.start();
    }

    function take(told: var) {
        if (told.heard === count)
            patience.stop();
        else if (told.programs)
            found = Rules.programs(told.programs);
        else if (told.menu)
            menu = Rules.menu(told.menu);
        else if (told.opens)
            menuWanted(told.opens);
    }

    Helper {
        id: helper
        purpose: "programs in the background"
        command: ["/usr/bin/python3", "-I", "-X", "utf8", Listing.pathOf(Qt.resolvedUrl("background.py").toString()),
            items.folder]
        onStarted: items.ask("hello", {})
        onTold: line => items.take(Rules.told(line))
        onEnded: {
            patience.stop();
            items.found = [];
            items.menu = null;
        }
    }

    // With the clock of the menu bar, so that a computer at rest is not woken once more.
    SystemClock { precision: SystemClock.Minutes; onMinutesChanged: items.ask("hello", {}) }

    Timer { id: patience; interval: 5000; onTriggered: helper.fail("does not answer") }
}
