// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    Has Hyprland dim no window from when this is made, for a picture of the screen with the colours that the programs
    draw, until \l end or until this goes. Hyprland ends it by itself after some seconds, should the program be killed.
*/
Scope {
    id: colours

    /*! Hyprland has answered: every picture of the screen that is asked for from now on is without the dimming. */
    property bool there: false

    // What Hyprland knows this by, once it has answered and until it is told that this is over.
    property string number
    property bool over: false

    /*! The pictures are there. */
    function end() {
        over = true;
        if (number !== "")
            Quickshell.execDetached(["hyprctl", "eval", `mgem.pictures.dimmed(${number})`]);
        number = "";
    }
    Component.onDestruction: end()

    Process {
        running: true
        command: ["hyprctl", "repl", "return mgem.pictures.undimmed()"]
        stdout: StdioCollector {
            onStreamFinished: {
                colours.number = /^\d+$/.test(text.trim()) ? text.trim() : "";
                colours.there = true;
                if (colours.over)
                    colours.end();
            }
        }
    }
}
