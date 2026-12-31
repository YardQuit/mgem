//@ pragma AppId mgem-programs
// SPDX-License-Identifier: GPL-3.0-or-later
// The window with the programs, as a program. bin/mgem-programs starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Menus
import Mgem.Settings

ShellRoot {
    Settings { id: settings }
    WindowMode { id: mode; values: settings.values }
    ProgramList { id: list }

    ProgramsWindow {
        id: window
        form: mode.form
        corner: mode.corner
        settings: settings
        oneClick: settings.values.oneClick
        programs: list.items
        onStarted: id => list.start(id)
        onFinished: Qt.quit()
    }

    ProgramMenus {
        program: "mgem-programs"
        menus: window.menus
    }
}
