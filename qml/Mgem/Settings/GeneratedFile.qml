// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    A file made from the settings, in ~/.local/state/mgem. It is written when its
    text changes, and stays for the next session.
*/
Scope {
    id: generated

    /*! The name of the file, with a folder if it has one. */
    required property string name
    /*! What is to be in it. */
    required property string text
    /*! Whether it is not to be written yet, as what it says is not known to be right. */
    property bool held: false
    readonly property string path: `${folders.state}/${name}`

    /*! The file has been changed. */
    signal written

    /*! Writes the file now, if its text has changed. */
    function write() {
        if (!held && file.text() !== text)
            file.setText(text);
    }

    // Settings and theme change together, and are written once.
    onTextChanged: Qt.callLater(write)
    onHeldChanged: Qt.callLater(write)
    // Not at once: the settings are read when all that starts with this is there, and until then they are the usual ones.
    Component.onCompleted: Qt.callLater(write)

    Folders { id: folders }

    FileView {
        id: file
        path: generated.path
        blockAllReads: true
        blockWrites: true
        printErrors: false
        onSaved: generated.written()
        onSaveFailed: console.warn("Cannot write " + path + ".")
    }
}
