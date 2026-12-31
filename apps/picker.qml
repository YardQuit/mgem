//@ pragma AppId mgem-picker
// SPDX-License-Identifier: GPL-3.0-or-later
// The window with the kept colours, as a program. bin/mgem-picker starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Picker
import Mgem.Settings

ShellRoot {
    Settings { id: config }

    PickerWindow {
        id: window
        mode: WindowMode { values: config.values }
        settings: config
        onFinished: Qt.quit()
    }

    ProgramMenus {
        program: "mgem-picker"
        menus: window.menus
    }
}
