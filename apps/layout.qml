//@ pragma AppId mgem-layout
// SPDX-License-Identifier: GPL-3.0-or-later
// The window with the saved layouts of Strip, as a program. bin/mgem-layout starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Layout
import Mgem.Menus
import Mgem.Settings

ShellRoot {
    Settings { id: config }
    Modes { id: workspaceModes }
    StripWidths { id: stripWidths; settings: config; modes: workspaceModes }

    LayoutWindow {
        id: window
        mode: WindowMode { values: config.values }
        settings: config
        strips: stripWidths
        modes: workspaceModes
        onFinished: Qt.quit()
    }

    ProgramMenus {
        program: "mgem-layout"
        menus: window.menus
    }
}
