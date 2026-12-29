// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*! The applets for the menu bar that other packages have installed. */
Scope {
    id: list

    /*! Whether they are to be looked for. */
    property bool wanted: true
    // Tests have a folder of their own.
    readonly property string folder: Quickshell.env("MGEM_APPLETS") || "/usr/share/quickshell/bar-applets"
    /*! The names of their folders in \l folder, each with a BarWidget.qml in it. */
    property var found: []

    Process {
        command: ["sh", "-c", 'cd "$1" 2> /dev/null && ls -d ./*/BarWidget.qml 2> /dev/null; true', "sh", list.folder]
        running: list.wanted
        stdout: StdioCollector {
            onStreamFinished: list.found = text.split("\n").map(line => /^\.\/([A-Za-z0-9._-]+)\/BarWidget\.qml$/.exec(line)?.[1])
                .filter(name => name)
        }
    }
}
