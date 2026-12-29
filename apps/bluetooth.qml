//@ pragma AppId mgem-bluetooth
// SPDX-License-Identifier: GPL-3.0-or-later
// The Bluetooth window as a program. bin/mgem-bluetooth starts it.
import QtQuick
import Quickshell
import Mgem.Bluetooth
import Mgem.Menus
import Mgem.Settings

ShellRoot {
    // Dresses the window as the settings say.
    Settings {}

    BluetoothWindow { onFinished: Qt.quit() }

    ProgramMenus { program: "mgem-bluetooth" }
}
