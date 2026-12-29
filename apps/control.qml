//@ pragma AppId mgem-control
// SPDX-License-Identifier: GPL-3.0-or-later
// The Control Panel as a program. bin/mgem-control starts it.
import QtQuick
import Quickshell
import Mgem.Control
import Mgem.Menus
import Mgem.Settings

ShellRoot {
    ControlWindow {
        settings: Settings {}
        onFinished: Qt.quit()
    }

    ProgramMenus { program: "mgem-control" }
}
