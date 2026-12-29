// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Settings
import "BackgroundRules.js" as Rules

/*!
    The programs that have run in the background, also in earlier sessions, for the Control Panel. They are kept
    in ~/.local/state/mgem/background.json, which mgem-shell writes.
*/
Scope {
    id: seen

    /*! The programs, each with its \c key and \c name. */
    property var programs: []
    property var added: []

    /*! Adds \a programs that run now, each with a \c key and a \c name. The name stays the one that it had first. */
    function add(programs: var) {
        added = programs;
        if (!pause.running)
            write();
    }

    function write() {
        if (added.every(one => seen.programs.some(known => known.key === one.key)))
            return;
        file.setText(Rules.withSeen(file.text(), added));
        read();
        pause.start();
    }

    function read() {
        programs = Rules.seen(file.text());
    }

    Component.onCompleted: read()

    // Programs that come and go all the time do not keep the disk busy.
    Timer { id: pause; interval: 2000; onTriggered: seen.write() }

    WatchedFile {
        id: file
        place: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/mgem/background.json"
        onChanged: seen.read()
    }
}
