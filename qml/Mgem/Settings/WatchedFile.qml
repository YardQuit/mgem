// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io

/*!
    A file that is read again whenever it changes, also when another program changes it.
    What \c text() returns is what the file holds at that moment.
*/
FileView {
    id: file

    /*! Its \c path. */
    required property string place

    /*! It was changed by someone, and is to be read again. */
    signal changed

    path: place
    // Read when it is asked for, and not before.
    preload: false
    blockAllReads: true
    blockWrites: true
    printErrors: false

    // Reading a file again takes its watch away for a moment, in which a change would be
    // missed. So the watch has a view of its own, which never reads.
    readonly property FileView watch: FileView {
        path: file.place
        preload: false
        printErrors: false
        watchChanges: true
        onFileChanged: {
            file.reload();
            file.changed();
        }
    }
}
