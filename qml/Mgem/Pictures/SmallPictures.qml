// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files

/*! The small pictures of files, which stay on the disk so that a folder is shown at once. */
Scope {
    id: small

    /*! The path of the folder with MGEM's. */
    readonly property string folder: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache")
        + "/mgem/pictures"

    /*! What \l forget was asked for is done. \a well says whether all of them are gone. */
    signal forgotten(well: bool)

    /*!
        Takes away those of the file at a path, which is not to be seen as it was: MGEM's and other programs'. \a names
        are other paths that led to it. One of them that is another file by now keeps its own.
    */
    function forget(path: string, names: var) {
        forgetting.command = ["/usr/bin/python3", "-I", Listing.pathOf(Qt.resolvedUrl("read.py").toString()),
            "--forget", folder, path].concat(names.filter(name => name));
        forgetting.running = true;
    }

    Process { id: forgetting; onExited: code => small.forgotten(code === 0) }
}
