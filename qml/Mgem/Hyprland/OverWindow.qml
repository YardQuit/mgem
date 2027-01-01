// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    Tells hyprland/permission.lua that this process is about to open a question for a permission, which then is placed
    and stays on top.
*/
Process {
    id: over

    /*! It can open now, whether or not Hyprland has taken it up. */
    signal ready

    /*! Says over the windows of which class it goes, where one of them is seen, or an empty text. */
    function place(windowClass: string) {
        const call = `mgem.permission.expect(${Quickshell.processId}, ${JSON.stringify(windowClass)})`;
        command = ["hyprctl", "eval", call];
        running = true;
        patience.restart();
    }

    function go() {
        if (!patience.running)
            return;
        patience.stop();
        ready();
    }

    onExited: go()

    readonly property Timer patience: Timer { interval: 1000; onTriggered: over.ready() }
}
