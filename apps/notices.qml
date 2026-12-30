//@ pragma AppId mgem-notices
// SPDX-License-Identifier: GPL-3.0-or-later
// The Notices window as a program. bin/mgem-notices starts it.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Notices
import Mgem.Settings

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: config }

    NoticesWindow {
        id: window
        mode: WindowMode { values: config.values }
        settings: config
        onFinished: Qt.quit()
        Component.onCompleted: show(Number(Quickshell.env("MGEM_NOTICE")) || 0)
    }

    // For bin/mgem-notices, when it is started again.
    IpcHandler {
        target: "window"

        function open(id: string): string {
            window.show(Number(id) || 0);
            return "ok";
        }
    }

    ProgramMenus { program: "mgem-notices" }
}
