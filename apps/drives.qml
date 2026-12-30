//@ pragma AppId mgem-drives
// SPDX-License-Identifier: GPL-3.0-or-later
// The Drives window as a program. bin/mgem-drives starts it.
import QtQuick
import Quickshell
import Mgem.Homeport
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: config }

    DrivesWindow {
        mode: WindowMode { values: config.values }
        onFinished: Qt.quit()
    }

    ProgramMenus { program: "mgem-drives" }
}
