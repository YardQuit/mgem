// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io

/*! Asks the system what the computer is. It is asked at the start, and again whenever it is run. */
Process {
    /*! What is known, by name. */
    property var facts: ({})

    // Process takes no children.
    readonly property Release release: Release {}

    command: ["sh", "-c", `
        say() { [ -z "$2" ] || printf '%s=%s\\n' "$1" "$2"; }
        say hyprland "$(hyprctl version 2>/dev/null | sed -n '1s/^Hyprland \\([^ ]*\\).*/\\1/p')"
        say system "$(. /etc/os-release && echo "$PRETTY_NAME")"
        say kernel "$(uname -r)"
        say computer "$(uname -n)"
        say processor "$(sed -n 's/^model name[[:space:]]*: //p' /proc/cpuinfo | head -n 1)"
        say memory "$(awk '/^MemTotal/ { printf "%.1f GB", $2 / 1048576 }' /proc/meminfo)"
        say disk "$(df -h --output=avail,size "$HOME" | awk 'NR == 2 { print $1 "B free of " $2 "B" }')"
        say graphics "$(lspci -mm 2>/dev/null | awk -F'"' '/VGA|3D|Display/ { print $4 " " $6 }' | paste -sd ',' | sed 's/,/, /g')"
    `]
    running: true
    stdout: StdioCollector {
        onStreamFinished: {
            const found = { mgem: release.line };
            for (const row of text.split("\n")) {
                const at = row.indexOf("=");
                if (at > 0)
                    found[row.slice(0, at)] = row.slice(at + 1);
            }
            facts = found;
        }
    }
}
