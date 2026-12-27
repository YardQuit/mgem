// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io

/*! A process that is started again when it ends by itself, less often when it ends at once. */
Process {
    id: kept

    /*! Whether it is to run. */
    property bool wanted: true

    readonly property Timer pause: Timer { interval: 500 }
    property double since: 0

    running: wanted && !pause.running
    onStarted: since = Date.now()
    onExited: {
        pause.interval = Date.now() - since > 10000 ? 1000 : Math.min(60000, pause.interval * 2);
        if (wanted)
            pause.start();
    }
}
