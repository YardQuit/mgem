// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import "PictureRules.js" as Rules

/*!
    Whether there may be a picture of the screen now, and what is on it. There may be none while the session is
    locked, a password is asked for or the screens go off, nor when Hyprland does not say. It keeps an eye on that
    for as long as it is \l watching.
*/
Scope {
    id: facts

    /*! Whether it looks again and again, or only when \l ask is called. */
    property bool watching: true

    /*! There may be one of what was on the screen when \l ask was called, with this as PictureRules.read returns it. */
    signal told(found: var)
    /*! There may be none, or no longer. \a why is as in PictureRules.read. */
    signal closed(why: string)

    // Whether someone waits for the answer, and whether the one that is on its way is from before that.
    property bool asked: false
    property bool stale: false

    /*! Asks once more. \l told or \l closed is the answer. */
    function ask() {
        asked = true;
        stale = reader.running;
        if (!stale)
            look();
    }

    function look() {
        reader.running = true;
        patience.restart();
    }

    function take(found: var) {
        patience.stop();
        if (found.closed) {
            closed(found.closed);
        } else if (asked && !stale) {
            asked = false;
            told(found);
        }
    }

    Process {
        id: reader
        command: Rules.command
        stdout: StdioCollector { onStreamFinished: facts.take(Rules.read(text)) }
        onRunningChanged: {
            if (!running && facts.stale) {
                facts.stale = false;
                facts.look();
            }
        }
    }

    Timer { id: patience; interval: 3000; onTriggered: facts.closed("silent") }

    // Hyprland has no event for the lock.
    Timer { interval: 500; repeat: true; running: facts.watching; onTriggered: if (!reader.running) facts.look() }
}
