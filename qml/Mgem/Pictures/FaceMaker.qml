// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files

/*!
    Makes the picture of an account: a PNG of 192 x 192 with nothing else in it, from a square of a picture, which is
    read in a sandbox, or from one of MGEM's drawings.
*/
Process {
    id: maker

    // One at a time, in the folder that goes at the logout.
    readonly property string file: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-face.png"
    property string drawing

    /*! It is made, as the file at \a path. */
    signal made(path: string)
    /*! It cannot be made, for the reason in \a words. */
    signal failed(words: string)

    /*! Takes the \a square of the picture at \a uri, with its \c x, \c y and \c side as parts of the picture's width. */
    function cut(uri: string, square: var) {
        drawing = "";
        run([uri, file, square.x, square.y, square.side]);
    }

    /*! Takes the drawing with this \a name, as \a svg. */
    function draw(name: string, svg: string) {
        drawing = svg;
        run(["-", file, name]);
    }

    function run(words: var) {
        stdinEnabled = true;
        exec(["/usr/bin/python3", "-I", Listing.pathOf(Qt.resolvedUrl("read.py").toString()), "--face", ...words]);
    }

    onStarted: {
        write(drawing);
        stdinEnabled = false;
    }
    onExited: code => {
        if (code === 0)
            made(file);
        else
            failed(code === 3 ? qsTr("Pictures are read by glycin, which is not installed.")
                : code === 4 ? qsTr("This picture is too large.") : qsTr("This picture cannot be read."));
    }
}
