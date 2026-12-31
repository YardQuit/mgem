// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io

/*! Reads the pictures of accounts, by mgem-faces of the package mgem-helpers, which checks them and makes them anew. */
Process {
    id: reader

    /*! The pictures by username, as Faces.icon takes them. Who has none is not there, and one with \c other has a
        picture that MGEM does not show. */
    property var faces: ({})

    /*! Reads those of the accounts with these \a names. It ends a reading that is under way. */
    function read(names: list<string>) {
        exec(["/usr/libexec/mgem-faces", ...names]);
    }

    stdout: StdioCollector {
        onStreamFinished: if (text !== "") reader.faces = JSON.parse(text)
    }
    stderr: SplitParser { onRead: line => console.warn(line) }
}
