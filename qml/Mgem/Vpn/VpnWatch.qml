// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.System
import "VpnRules.js" as Rules

/*!
    Follows whether a VPN is up, for the menu bar. NetworkManager tells when something changes, so nothing is asked in
    between.
*/
Scope {
    id: watch

    /*! Whether it is wanted. */
    property bool wanted: true
    /*! Whether a VPN is up. */
    property bool up: false

    onWantedChanged: if (!wanted) up = false

    Kept {
        wanted: watch.wanted
        command: Listing.tied(["gdbus", "monitor", "--system", "--dest", "org.freedesktop.NetworkManager"])
        stdinEnabled: true
        // What there is already is not told of, and what changed while it did not run was missed.
        onStarted: soon.restart()
        stdout: SplitParser { onRead: line => { if (Rules.concerns(line)) soon.restart(); } }
    }

    // A connection that comes up is told of in several lines.
    Timer {
        id: soon
        interval: 300
        // Set while nmcli runs, this has it run once more afterwards.
        onTriggered: active.running = watch.wanted
    }

    Process {
        id: active
        // One that hangs would keep the next from being started.
        command: ["timeout", "10", "nmcli", "--terse", "--fields", "TYPE,STATE", "connection", "show", "--active"]
        stdout: StdioCollector { onStreamFinished: watch.up = watch.wanted && Rules.isUp(text) }
    }
}
