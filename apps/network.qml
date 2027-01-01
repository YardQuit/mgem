//@ pragma AppId mgem-network
// SPDX-License-Identifier: GPL-3.0-or-later
// The Network window as a program. bin/mgem-network starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Network
import Mgem.Settings

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: config }

    NetworkWindow {
        id: window
        mode: WindowMode { values: config.values }
        onFinished: Qt.quit()
    }

    Summoned {
        program: "mgem-network"
        onChosen: which => window.choose(which)
    }

    ProgramMenus { program: "mgem-network" }
}
