//@ pragma AppId mgem-shortcuts
// SPDX-License-Identifier: GPL-3.0-or-later
// The Shortcuts window as a program. bin/mgem-shortcuts starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings
import Mgem.Shortcuts

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: settings }

    ShortcutsWindow {
        mode: WindowMode { values: settings.values }
        layouts: settings.values.stripLayouts
        onFinished: Qt.quit()
    }

    ProgramMenus { program: "mgem-shortcuts" }
}
