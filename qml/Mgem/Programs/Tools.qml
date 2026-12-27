// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*! The programs that look after the computer and what it is connected to, for the menus that open them. */
Scope {
    id: tools

    // Each needs a program or a file.
    readonly property var all: [
        { name: qsTr("Network"), program: "mgem-network", needs: "nmcli" },
        { name: qsTr("Bluetooth"), program: "mgem-bluetooth", needs: "bluetoothctl" },
        { name: qsTr("Drives"), program: "mgem-drives", needs: "homeport" },
        { name: qsTr("Remote"), program: "gliff", needs: "gliff" },
        { name: qsTr("Firewall"), program: "mgem-firewall", needs: "firewall-cmd" },
        { name: qsTr("SSH"), program: "mgem-ssh", needs: "ssh-keygen" },
        { name: qsTr("Users"), program: "mgem-users", needs: "/usr/share/dbus-1/system-services/org.freedesktop.Accounts.service" },
        { name: qsTr("Shortcuts"), program: "mgem-shortcuts", needs: "hyprctl" }
    ]

    /*! Those that have what they need, each with its \c name and \c program. */
    property var items: []

    Process {
        command: ["sh", "-c", 'for name; do { command -v "$name" > /dev/null || [ -f "$name" ]; } && echo "$name"; done; true', "sh", ...tools.all.map(tool => tool.needs)]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const found = text.split("\n");
                tools.items = tools.all.filter(tool => found.includes(tool.needs));
            }
        }
    }
}
