// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Files
import "Rules.js" as Rules

/*! Says when drives are put in, taken out, mounted or unmounted. */
Scope {
    id: root

    /*! What was read last is not to be trusted: it is asked for again every five seconds. */
    property bool unsure: false

    /*! The drives are to be read again. */
    signal changed

    Watcher {
        id: watch
        watching: Rules.watchCommand
        running: true
        onNoticed: settle.start()
    }

    // A drive that is put in tells of many changes at once.
    Timer { id: settle; interval: 300; onTriggered: root.changed() }

    // Without the watching, look now and then, and try to start it again.
    Timer {
        interval: 5000
        repeat: true
        running: !watch.running || root.unsure
        onTriggered: {
            watch.running = true;
            root.changed();
        }
    }
}
