// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    A file made from the settings, in ~/.local/state/mgem unless another folder is
    given. It is written when its text changes, and stays for the next session.
*/
Scope {
    id: generated

    /*! The name of the file, with a folder if it has one. */
    required property string name
    /*! What is to be in it. */
    required property string text
    property string folder: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/mgem"
    readonly property string path: folder + "/" + name

    /*! The file has been changed. */
    signal written

    /*! Writes the file now, if its text has changed. */
    function write() {
        if (file.text() !== text)
            file.setText(text);
    }

    // Settings and theme change together, and are written once.
    onTextChanged: Qt.callLater(write)
    Component.onCompleted: write()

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
