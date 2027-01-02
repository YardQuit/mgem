//@ pragma AppId mgem-bluetooth
// SPDX-License-Identifier: GPL-3.0-or-later
// The Bluetooth window as a program. bin/mgem-bluetooth starts it.
import QtQuick
import Quickshell
import Mgem.Bluetooth
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: config }

    BluetoothWindow {
        mode: WindowMode { values: config.values }
        onFinished: Qt.quit()
    }

    Summoned { program: "mgem-bluetooth" }

    ProgramMenus { program: "mgem-bluetooth" }
}
