//@ pragma AppId mgem-vpn
// SPDX-License-Identifier: GPL-3.0-or-later
// The VPN window as a program. bin/mgem-vpn starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings
import Mgem.Vpn

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: config }

    VpnWindow {
        mode: WindowMode { values: config.values }
        onFinished: Qt.quit()
    }

    ProgramMenus { program: "mgem-vpn" }
}
