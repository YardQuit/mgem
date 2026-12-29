// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import "PointerRules.js" as Rules

/*! The mice, touchpads and other pointing devices. It follows as they come and go. */
Scope {
    id: pointers

    /*! The devices, as PointerRules.all returns them. There are none until Hyprland was asked. */
    readonly property var devices: asked ? Rules.all(answer, kernel, kept) : []
    /*! The names of those that have settings, which are listed also while they are not connected. */
    property var kept: []
    /*! Whether it is wanted now. Nothing is asked before. */
    property bool whole: false

    property bool asked: false
    // The last one that said something.
    property string answer
    property string kernel

    // Hyprland does not tell when one is plugged in.
    Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: pointers.whole
        onTriggered: asking.running = true
    }

    Process {
        id: asking
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                file.reload();
                pointers.kernel = file.text();
                if (Rules.namesIn(text))
                    pointers.answer = text;
                pointers.asked = true;
            }
        }
    }

    // The tests have another file.
    FileView {
        id: file
        path: Quickshell.env("MGEM_INPUT_FILE") || "/proc/bus/input/devices"
        preload: false
        blockAllReads: true
        printErrors: false
    }
}
