// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io
import "ColourForms.js" as ColourForms

/*! Takes a colour from the screen with the magnifier, which is a program of its own. */
Process {
    id: pick

    /*! The person took this \a colour, as "#rrggbb". */
    signal picked(colour: string)

    /*! Shows the magnifier. */
    function start() {
        running = true;
    }

    command: ["mgem-picker", "pick", "--print"]
    stdout: StdioCollector {
        onStreamFinished: {
            const colour = ColourForms.read(text);
            if (colour)
                pick.picked(colour);
        }
    }
}
