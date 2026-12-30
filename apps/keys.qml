//@ pragma AppId mgem-keys
// SPDX-License-Identifier: GPL-3.0-or-later
// The Keys window as a program. bin/mgem-keys starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Keys
import Mgem.Menus
import Mgem.Settings

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: config }

    KeysWindow {
        id: keys
        mode: WindowMode { values: config.values }
        settings: config
        // Quitting at once would kill what is being done, and leave what that has half done.
        onFinished: keys.leave()
        onLeft: Qt.quit()
    }

    ProgramMenus { program: "mgem-keys" }
}
