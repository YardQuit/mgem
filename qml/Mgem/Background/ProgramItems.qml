// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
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
    // The start of a line that is not whole yet, and how much came since when.
    property string rest
    property int came: 0
    property double since: 0
    // When it has ended.
    property var ends: []

    /*! Asks for something, with \a more that it needs. */
    function ask(what: string, more: var) {
        if (!helper.running)
            return;
        if (what === "menu")
            menu = null;
        helper.write(JSON.stringify(Object.assign({ id: ++count, do: what }, more)) + "\n");
        if (!patience.running)
            patience.start();
    }

    function hear(data: string) {
        const now = Date.now();
        if (now - since > 1000) {
            since = now;
            came = 0;
        }
        came += data.length;
        const lines = (rest + data).split("\n");
        rest = lines.pop();
        if (came > Rules.mostHeard || rest.length > Rules.mostHeard) {
            fail("says too much");
            return;
        }
        for (const line of lines)
            take(Rules.told(line));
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

    function fail(why: string) {
        console.warn("The helper for programs in the background " + why);
        rest = "";
        helper.signal(9);
    }

    Process {
        id: helper
        running: true
        command: ["/usr/bin/python3", "-I", "-X", "utf8", Listing.pathOf(Qt.resolvedUrl("background.py").toString()),
            items.folder]
        stdinEnabled: true
        // As it comes, since a line could be of any length.
        stdout: SplitParser { splitMarker: ""; onRead: data => items.hear(data) }
        stderr: SplitParser { onRead: line => console.warn(line.slice(0, 500)) }
        onStarted: items.ask("hello", {})
        onExited: {
            patience.stop();
            items.rest = "";
            items.found = [];
            items.menu = null;
            const now = Date.now();
            items.ends = items.ends.filter(end => now - end < 600000).concat(now);
            if (items.ends.length <= Rules.mostStarts)
                pause.start();
            else
                console.warn("The icons of programs in the background stay away until the next login");
        }
    }

    // With the clock of the menu bar, so that a computer at rest is not woken once more.
    SystemClock { precision: SystemClock.Minutes; onMinutesChanged: items.ask("hello", {}) }

    Timer { id: pause; interval: 1000; onTriggered: helper.running = true }
    Timer { id: patience; interval: 5000; onTriggered: items.fail("does not answer") }
}
