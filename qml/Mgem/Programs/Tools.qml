// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*! The programs that look after the computer and what it is connected to, for the menus that open them. */
Scope {
    id: tools

    // Each needs a program or a file.
    readonly property var all: [
        {
            name: qsTr("Network"), program: "mgem-network", needs: "nmcli",
            about: qsTr("Wi-Fi and cables: what is connected, and what is near.")
        },
        {
            name: qsTr("Bluetooth"), program: "mgem-bluetooth", needs: "bluetoothctl",
            about: qsTr("Headphones, keyboards and other devices without a cable.")
        },
        {
            name: qsTr("Drives"), program: "mgem-drives", needs: "homeport",
            about: qsTr("The drives of the computer, and where they are mounted.")
        },
        {
            name: qsTr("Remote"), program: "gliff", needs: "gliff",
            about: qsTr("The screen of another computer, in a window here.")
        },
        {
            name: qsTr("Firewall"), program: "mgem-firewall", needs: "firewall-cmd",
            about: qsTr("What other computers can reach on this one.")
        },
        {
            name: qsTr("SSH"), program: "mgem-ssh", needs: "ssh-keygen",
            about: qsTr("Logging in here from another computer, and the keys that may.")
        },
        {
            name: qsTr("Keys"), program: "mgem-keys", needs: "gpg",
            about: qsTr("Your GPG and SSH keys: when they end, renewing them, backups, and the keys of others.")
        },
        {
            name: qsTr("Users"), program: "mgem-users",
            needs: "/usr/share/dbus-1/system-services/org.freedesktop.Accounts.service",
            about: qsTr("Who can log in, and who is an administrator.")
        },
        {
            name: qsTr("Shortcuts"), program: "mgem-shortcuts", needs: "hyprctl",
            about: qsTr("The keys that start programs and move windows.")
        }
    ]

    /*! Those that have what they need, each with its \c name, its \c program and what it is \c about. */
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
