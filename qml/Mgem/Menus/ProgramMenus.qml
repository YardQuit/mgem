// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.About
import "MenuRules.js" as Rules

/*!
    Puts the menus of a program in the bar at the top while one of its windows is in use, and has its About window.
    A program without menus gets only "About" in Desk, and the bar keeps the desktop's other menus.
*/
Scope {
    id: menu

    /*! The name of the command, such as "mgem-text". */
    required property string program
    /*! The menus, a list of AppMenu. */
    property var menus: []

    /*! Whether the bar takes the menus. Without it, as in another desktop, they are nowhere. */
    readonly property bool shown: socket.connected

    readonly property bool active: Qt.application.state === Qt.ApplicationActive
    readonly property string told: Rules.told(Catalogue.programs[program].name, active, menus)
    // What was chosen. It waits until the bar has given the keyboard back: only the window in use has the clipboard.
    property string asked: ""

    // Does what was chosen.
    function act() {
        const item = Rules.chosen(asked, menus);
        asked = "";
        patience.stop();
        if (item === "about")
            about.visible = true;
        else
            item?.triggered();
    }

    onActiveChanged: if (active && asked !== "") Qt.callLater(act)

    Timer { id: patience; interval: 500; onTriggered: menu.act() }

    // Tells the bar how things are now.
    function tell() {
        if (!socket.connected)
            return;
        socket.write(told);
        socket.flush();
    }

    // Several things change at once.
    onToldChanged: Qt.callLater(tell)

    Socket {
        id: socket
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-menus-" + Quickshell.env("WAYLAND_DISPLAY")
        connected: true
        onConnectionStateChanged: menu.tell()
        parser: SplitParser {
            onRead: line => {
                menu.asked = line;
                if (menu.active)
                    menu.act();
                else
                    patience.restart();
            }
        }
    }

    // mgem-shell may have been started again.
    Timer {
        interval: 3000
        repeat: true
        running: !socket.connected && (Quickshell.env("XDG_CURRENT_DESKTOP") ?? "").split(":").includes("MGEM")
        onTriggered: socket.connected = true
    }

    AboutWindow {
        id: about
        program: menu.program
    }
}
