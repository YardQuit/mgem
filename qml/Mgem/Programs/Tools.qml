// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.About

/*! The programs that look after the computer and what it is connected to, for the menus that open them. */
Scope {
    id: tools

    // Each needs a program or a file.
    readonly property var all: [
        {
            name: qsTr("Network"), program: "mgem-network", needs: "nmcli",
            about: Catalogue.programs["mgem-network"].sentence
        },
        {
            name: qsTr("VPN"), program: "mgem-vpn", needs: "nmcli",
            about: Catalogue.programs["mgem-vpn"].sentence
        },
        {
            name: qsTr("Bluetooth"), program: "mgem-bluetooth", needs: "bluetoothctl",
            about: Catalogue.programs["mgem-bluetooth"].sentence
        },
        {
            name: qsTr("Drives"), program: "mgem-drives", needs: "homeport",
            about: Catalogue.programs["mgem-drives"].sentence
        },
        {
            name: qsTr("Remote"), program: "gliff", needs: "gliff",
            about: qsTr("The screen of another computer, in a window here.")
        },
        {
            name: qsTr("Firewall"), program: "mgem-firewall", needs: "firewall-cmd",
            about: Catalogue.programs["mgem-firewall"].sentence
        },
        {
            name: qsTr("SSH"), program: "mgem-ssh", needs: "ssh-keygen",
            about: Catalogue.programs["mgem-ssh"].sentence
        },
        {
            name: qsTr("Keys"), program: "mgem-keys", needs: "gpg",
            about: Catalogue.programs["mgem-keys"].sentence
        },
        {
            name: qsTr("Users"), program: "mgem-users",
            needs: "/usr/share/dbus-1/system-services/org.freedesktop.Accounts.service",
            about: Catalogue.programs["mgem-users"].sentence
        },
        {
            name: qsTr("Layouts"), program: "mgem-layout", needs: "hyprctl",
            about: Catalogue.programs["mgem-layout"].sentence
        },
        {
            name: qsTr("Shortcuts"), program: "mgem-shortcuts", needs: "hyprctl",
            about: Catalogue.programs["mgem-shortcuts"].sentence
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
