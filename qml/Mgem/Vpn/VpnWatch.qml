// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.System
import "VpnRules.js" as Rules

/*!
    Follows what NetworkManager tells for the menu bar: whether a VPN is up, and that something about connections has
    changed. Nothing is asked in between.
*/
Scope {
    id: watch

    /*! Whether it is wanted to know of VPNs. */
    property bool wanted: true
    /*! Whether a VPN is up. */
    property bool up: false
    /*! Whether it is wanted to know when NetworkManager has come. */
    property bool awaited: false
    /*! Whether NetworkManager has been there. It stays true should it stop. */
    property bool there: false
    /*! Whether \l changed is wanted. */
    property bool following: false

    /*! A connection or an address has changed, or may have. */
    signal changed

    onWantedChanged: if (!wanted) up = false

    Kept {
        wanted: watch.wanted || watch.following || watch.awaited && !watch.there
        command: Listing.tied(["gdbus", "monitor", "--system", "--dest", "org.freedesktop.NetworkManager"])
        stdinEnabled: true
        // What there is already is not told of, and what changed while it did not run was missed.
        onStarted: soon.restart()
        stdout: SplitParser {
            onRead: line => {
                // gdbus says this when it starts, and whenever NetworkManager comes.
                if (line.startsWith("The name org.freedesktop.NetworkManager is owned by"))
                    watch.there = true;
                if (Rules.concerns(line))
                    soon.restart();
                if (watch.following && Rules.touches(line))
                    settled.restart();
            }
        }
    }

    // A connection that comes up is told of in several lines.
    Timer {
        id: soon
        interval: 300
        // Set while nmcli runs, this has it run once more afterwards.
        onTriggered: active.running = watch.wanted
    }

    Timer {
        id: settled
        interval: 300
        onTriggered: watch.changed()
    }

    Process {
        id: active
        // One that hangs would keep the next from being started.
        command: ["timeout", "10", "nmcli", "--terse", "--fields", "TYPE,STATE", "connection", "show", "--active"]
        stdout: StdioCollector { onStreamFinished: watch.up = watch.wanted && Rules.isUp(text) }
    }
}
