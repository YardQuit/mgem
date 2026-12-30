//@ pragma AppId mgem-firewall
// SPDX-License-Identifier: GPL-3.0-or-later
// The Firewall window as a program. bin/mgem-firewall starts it.
import QtQuick
import Quickshell
import Mgem.Firewall
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: config }

    FirewallWindow {
        mode: WindowMode { values: config.values }
        onFinished: Qt.quit()
    }

    ProgramMenus { program: "mgem-firewall" }
}
