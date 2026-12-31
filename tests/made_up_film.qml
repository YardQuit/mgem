// SPDX-License-Identifier: GPL-3.0-or-later
// A white window that keeps the screen lit as a player does while a film goes on, for depth.sh. "stop" ends the film.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    FloatingWindow {
        id: player
        title: "player"
        color: "#ffffff"
        implicitWidth: 300
        implicitHeight: 200

        IdleInhibitor { id: lit; window: player; enabled: true }

        // What moves in a film.
        Rectangle {
            id: mark
            x: 200
            y: 100
            width: 20
            height: 20
            color: "#808080"
            NumberAnimation on x { from: 200; to: 260; duration: 1000; loops: Animation.Infinite; running: true }
        }
    }

    IpcHandler {
        target: "film"
        function stop(): void { lit.enabled = false; }
    }
}
