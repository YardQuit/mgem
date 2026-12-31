// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io

/*! Reads the pictures of accounts, by mgem-faces of the package mgem-helpers, which checks them and makes them anew. */
Process {
    id: reader

    /*! The usernames of the accounts. */
    property list<string> names
    /*! The pictures by username, as Faces.icon takes them. Who has none is not there. */
    property var faces: ({})

    /*! Reads them again. */
    function read() {
        // It ends one that is under way, which may have read an older one.
        if (names.length > 0)
            exec(["/usr/libexec/mgem-faces", ...names]);
    }

    onNamesChanged: read()
    stdout: StdioCollector {
        onStreamFinished: if (text !== "") reader.faces = JSON.parse(text)
    }
    stderr: SplitParser { onRead: line => console.warn(line) }
}
