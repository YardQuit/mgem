// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io

/*! Runs a command that prints a line for each change, and says so. */
Process {
    id: watcher

    /*! The command and its arguments. */
    required property list<string> watching

    /*! Something has changed. */
    signal noticed

    // The input closes when this program ends, however it ends. The watching then
    // ends too; the command alone would stay behind.
    command: ["sh", "-c", 'exec 3<&0; "$@" 3<&- & watch=$!; '
        + '{ read -r _ <&3; kill $watch; } & input=$!; trap "kill $watch" TERM; '
        + 'wait $watch; kill $input', "sh", ...watching]
    stdinEnabled: true
    stdout: SplitParser { onRead: watcher.noticed() }
}
