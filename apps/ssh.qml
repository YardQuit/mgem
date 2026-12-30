//@ pragma AppId mgem-ssh
// SPDX-License-Identifier: GPL-3.0-or-later
// The SSH window as a program. bin/mgem-ssh starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings
import Mgem.Ssh

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: config }

    SshWindow {
        mode: WindowMode { values: config.values }
        onFinished: Qt.quit()
    }

    ProgramMenus { program: "mgem-ssh" }
}
