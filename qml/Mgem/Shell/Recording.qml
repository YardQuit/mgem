// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    What the menu bar shows of a recording of the screen. The helper that makes it connects to this and sends a line
    each second, as helpers/cmd/mgem-keep-picture/sign.go says. It records only for as long as it is answered, so that
    nothing is recorded that the bar does not show, and the sign goes with the helper, however that ends.
*/
Scope {
    id: recording

    /*!
        What it does: "recording", "paused" while there may be no picture or its window cannot be seen, "saving", or
        empty.
    */
    readonly property string state: told[0]
    /*! How long it is, such as "0:12". */
    readonly property string length: Math.floor(told[1] / 60) + ":" + String(told[1] % 60).padStart(2, "0")

    property var told: ["", 0]
    // The helper that is connected.
    property var link: null

    /*! Ends the recording and has it saved, or breaks off the saving. */
    function stop() {
        link?.write("stop\n");
        link?.flush();
    }

    SocketServer {
        active: true
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-recording-" + Quickshell.env("WAYLAND_DISPLAY")
        handler: Socket {
            id: helper

            function hear(line: string) {
                const found = /^(recording|paused|saving) (\d{1,4})$/.exec(line);
                // While one is shown there is no answer for another, which then does not record.
                if (!found || recording.link && recording.link !== helper)
                    return;
                recording.link = helper;
                recording.told = [found[1], Number(found[2])];
                write("seen\n");
                flush();
            }

            function gone() {
                if (recording.link !== helper)
                    return;
                recording.link = null;
                recording.told = ["", 0];
            }

            parser: SplitParser { onRead: line => helper.hear(line) }
            onConnectionStateChanged: if (!connected) gone()
            Component.onDestruction: gone()
        }
    }
}
