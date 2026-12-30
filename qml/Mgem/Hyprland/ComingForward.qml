// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io

/*!
    Lets a program come to the front for a moment, after the person has asked it for something outside its own
    windows. Otherwise Hyprland only marks a window that wants that.
*/
Process {
    id: forward

    /*! Allows it for two seconds. */
    function allow() {
        over.restart();
        set(true);
    }

    function set(on: bool) {
        exec(["hyprctl", "eval", `hl.config({ misc = { focus_on_activate = ${on} } })`]);
    }

    // The answer is of no use to anyone.
    stdout: StdioCollector {}

    readonly property Timer over: Timer { interval: 2000; onTriggered: forward.set(false) }
}
