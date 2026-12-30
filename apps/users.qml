//@ pragma AppId mgem-users
// SPDX-License-Identifier: GPL-3.0-or-later
// The Users window as a program. bin/mgem-users starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings
import Mgem.Users

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: config }

    UsersWindow {
        id: window
        mode: WindowMode { values: config.values }
        // An account is made to its end without the window, which comes back if something went wrong.
        property bool leaving: false
        function endIfDone() {
            if (!leaving || busy)
                return;
            leaving = false;
            if (trouble === "")
                Qt.quit();
            else
                visible = true;
        }
        onFinished: {
            if (!busy) {
                Qt.quit();
                return;
            }
            leaving = true;
            visible = false;
        }
        onBusyChanged: Qt.callLater(endIfDone)
    }

    ProgramMenus { program: "mgem-users" }
}
