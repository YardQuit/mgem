// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import "BarRules.js" as BarRules

/*!
    What the menu bar shows of the screens and windows that programs are given by way of the desktop portal.
    mgem-share-portal connects to this while something is shared, and sends the whole list as a line of JSON whenever
    it changes, as helpers/cmd/mgem-share-portal/bar.go says. It connects anew to an mgem-shell that has started again.
    When it ends, however that is, nothing of it is shared any longer. Any program of the person's can connect, so each
    has a list of its own, and what one says takes nothing of another out of the menu bar.
*/
Scope {
    id: sharing

    /*!
        What is shared, the oldest first: each with a \c number, the program \c who has it, \c what it is, \c since
        when, in seconds since 1970, and the connection \c from which that is known.
    */
    property var list: []

    /*! Ends \a one of the list. */
    function stop(one: var) { say(one.from, `stop ${one.number}`); }

    /*! Ends all that is shared. */
    function stopAll() { new Set(list.map(one => one.from)).forEach(from => say(from, "stop")); }

    function say(link: Socket, line: string) {
        link.write(line + "\n");
        link.flush();
    }

    SocketServer {
        active: true
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-sharing-" + Quickshell.env("WAYLAND_DISPLAY")
        handler: Socket {
            id: helper

            function hear(line: string) {
                const list = BarRules.shared(line);
                if (list)
                    sharing.list = BarRules.sharedWith(sharing.list, helper, list);
            }

            function gone() { sharing.list = BarRules.sharedWith(sharing.list, helper, []); }

            parser: SplitParser { onRead: line => helper.hear(line) }
            onConnectionStateChanged: if (!connected) gone()
            Component.onDestruction: gone()
        }
    }
}
