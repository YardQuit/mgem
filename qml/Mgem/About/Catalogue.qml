// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

/*!
    What each program of MGEM is called and what it is for. About, the menu bar and the Control Panel take it from
    here, and the Comment of the program's .desktop file says the same.
*/
QtObject {
    /*!
        By the name of the command, with "" for MGEM itself. Each has a \c name, an \c icon, a \c sentence, and
        where it matters \c restsOn, the library or service it rests on. A program with a version of its own, not
        MGEM's, gives it as \c version.
    */
    readonly property var programs: ({
        "": {
            name: "MGEM", icon: "mgem-symbolic",
            sentence: qsTr("The Modern Graphics Environment Manager.")
        },
        "mgem-bluetooth": {
            name: qsTr("Bluetooth"), icon: "mgem-bluetooth", restsOn: "BlueZ",
            sentence: qsTr("Headphones, keyboards and other devices without a cable.")
        },
        "mgem-control": {
            name: qsTr("Control Panel"), icon: "preferences-system",
            sentence: qsTr("Sets the look, the screens, the sound and more.")
        },
        "mgem-drives": {
            name: qsTr("Drives"), icon: "drive-harddisk", restsOn: "Homeport",
            sentence: qsTr("The drives of the computer, and where they are mounted.")
        },
        "mgem-files": {
            name: qsTr("Files"), icon: "folder",
            sentence: qsTr("Looks through folders and changes files.")
        },
        "mgem-firewall": {
            name: qsTr("Firewall"), icon: "mgem-firewall", restsOn: "firewalld",
            sentence: qsTr("What other computers can reach on this one.")
        },
        "mgem-keys": {
            name: qsTr("Keys"), icon: "dialog-password", restsOn: "GnuPG and OpenSSH",
            sentence: qsTr("Your GPG and SSH keys: when they end, renewing them, backups, and the keys of others.")
        },
        "mgem-layout": {
            name: qsTr("Layouts"), icon: "mgem-layout",
            sentence: qsTr("Saves the widths of windows in Strip and uses them again.")
        },
        "mgem-network": {
            name: qsTr("Network"), icon: "network-workgroup", restsOn: "NetworkManager",
            sentence: qsTr("Wi-Fi and cables: what is connected, and what is near.")
        },
        "mgem-notices": {
            name: qsTr("Notices"), icon: "mgem-notices",
            sentence: qsTr("What programs have told, also when you were away.")
        },
        "mgem-pdf": {
            name: qsTr("PDF"), icon: "application-pdf", restsOn: "Poppler",
            sentence: qsTr("Shows PDF documents.")
        },
        "mgem-picker": {
            name: qsTr("Colours"), icon: "mgem-picker",
            sentence: qsTr("Takes colours from the screen, keeps them and compares them.")
        },
        "mgem-pictures": {
            name: qsTr("Pictures"), icon: "image-x-generic", restsOn: "glycin",
            sentence: qsTr("Shows pictures and goes through a folder of them.")
        },
        "mgem-programs": {
            name: qsTr("Programs"), icon: "applications-other",
            sentence: qsTr("Shows the programs of this computer and starts them.")
        },
        "mgem-screenshot": {
            name: qsTr("Screenshot"), icon: "mgem-screenshot",
            sentence: qsTr("Takes pictures of the screen, cuts them and draws on them, and records it as a GIF.")
        },
        "mgem-shortcuts": {
            name: qsTr("Shortcuts"), icon: "preferences-desktop-keyboard-shortcuts",
            sentence: qsTr("The keys that start programs and move windows.")
        },
        "mgem-ssh": {
            name: qsTr("SSH"), icon: "mgem-ssh", restsOn: "OpenSSH",
            sentence: qsTr("Logging in here from another computer, and the keys that may.")
        },
        "mgem-terminal": {
            name: qsTr("Terminal"), icon: "utilities-terminal", restsOn: "libghostty-vt",
            sentence: qsTr("Runs a shell and programs that write in a window.")
        },
        "mgem-text": {
            name: qsTr("Text"), icon: "text-x-generic",
            sentence: qsTr("Writes and changes texts.")
        },
        "mgem-users": {
            name: qsTr("Users"), icon: "mgem-users", restsOn: "AccountsService",
            sentence: qsTr("Who can log in, and who is an administrator.")
        },
        "mgem-vpn": {
            name: qsTr("VPN"), icon: "network-vpn", restsOn: "NetworkManager",
            sentence: qsTr("Connects to VPNs, with WireGuard or OpenVPN.")
        }
    })
}
