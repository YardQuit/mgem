// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "MenuRules.js" as Rules

/*!
    Hears from the programs what menus they have, in mgem-shell, and knows which of them is in use.
    Where the focus follows the pointer, the way to the bar can lead over another window. So the
    program changes only after a moment, and one that the pointer has just passed waits until it leaves the bar.
*/
Scope {
    id: listener

    /*! The program in use, as MenuRules.read returns it, or null for the desktop and for programs that tell nothing. */
    readonly property var program: front?.told ?? null
    /*! Whether a menu is open. The program stays the same then. */
    property bool open: false
    /*! Whether the pointer is in the bar. */
    property bool hovered: false

    property var front: null
    property var next: null
    // How many programs are connected.
    property int links: 0
    // The change that the pointer has overtaken.
    property bool late: false

    /*! Tells the program that an item was chosen, by the places of the menu and the item in \l program. */
    function choose(menu: int, item: int) {
        send(Rules.choice(menu, item, program?.menus[menu]?.items[item]?.text ?? ""));
    }

    /*! Asks the program to tell about itself. */
    function about() {
        send(Rules.about());
    }

    function send(line: string) {
        front?.write(line);
        front?.flush();
    }

    function want(one: var) {
        next = one;
        // The pointer has just come over it.
        late = hovered && !open && arrival.running;
        if (!late)
            pause.restart();
    }

    function gone(one: var) {
        if (next === one)
            next = null;
        if (front === one)
            front = null;
    }

    onOpenChanged: if (!open) pause.restart()
    onHoveredChanged: {
        if (hovered)
            arrival.restart();
        if (hovered && pause.running && !open) {
            pause.stop();
            late = true;
        } else if (!hovered && late) {
            late = false;
            pause.restart();
        }
    }

    // A window that comes to the front later has nothing to do with the way to the bar.
    Timer { id: arrival; interval: 400 }

    Timer {
        id: pause
        interval: 200
        onTriggered: if (!listener.open) listener.front = listener.next
    }

    SocketServer {
        active: true
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-menus-" + Quickshell.env("WAYLAND_DISPLAY")
        handler: Socket {
            id: link
            property var told: null
            // The end of what has come, not a whole line yet, and the newest line that is whole.
            property string rest: ""
            property string line: ""
            property bool counted: false

            // Only how things are now counts, however fast a program tells it.
            readonly property Timer soon: Timer {
                interval: 30
                onTriggered: link.hear()
            }

            function take(piece: string) {
                if (!connected)
                    return;
                const lines = (rest + piece).split("\n");
                rest = lines.pop();
                if (rest.length > Rules.longestLine || lines.some(one => one.length > Rules.longestLine)) {
                    drop();
                } else if (lines.length > 0) {
                    line = lines.pop();
                    soon.start();
                }
            }

            function hear() {
                const found = Rules.read(line), before = told?.active ?? false;
                line = "";
                if (!found)
                    return;
                told = found;
                if (found.active && !before)
                    listener.want(link);
                else if (!found.active && listener.next === link)
                    listener.want(null);
            }

            function drop() {
                rest = line = "";
                // Not while it is being read from.
                Qt.callLater(() => connected = false);
            }

            // Quickshell keeps this object when the program is gone, so what it holds is let go.
            function settle() {
                if (connected && !counted) {
                    counted = true;
                    if (++listener.links > 64)
                        drop();
                } else if (!connected && counted) {
                    counted = false;
                    listener.links--;
                    soon.stop();
                    rest = line = "";
                    listener.gone(link);
                    told = null;
                }
            }

            parser: SplitParser { splitMarker: ""; onRead: piece => link.take(piece) }
            onConnectionStateChanged: settle()
            Component.onCompleted: settle()
            Component.onDestruction: listener.gone(link)
        }
    }
}
