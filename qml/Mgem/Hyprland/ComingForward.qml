// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io

/*!
    Lets a program come to the front for a moment, after the person has asked it for something outside its own
    windows. Otherwise Hyprland only marks a window that wants that.
*/
Process {
    /*! Allows it for two seconds. Hyprland counts them itself, so that it ends also when we do. */
    function allow() {
        exec(["hyprctl", "eval", "mgem.let_forward()"]);
    }

    // The answer is of no use to anyone.
    stdout: StdioCollector {}
}
