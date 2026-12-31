// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io
import "Listing.js" as Listing

/*! Runs a command that prints a line for each change, and says so. */
Process {
    id: watcher

    /*! The command and its arguments. */
    required property list<string> watching

    /*! Something has changed. */
    signal noticed

    command: Listing.tied(watching)
    stdinEnabled: true
    stdout: SplitParser { onRead: watcher.noticed() }
}
