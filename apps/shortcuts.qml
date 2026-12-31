//@ pragma AppId mgem-shortcuts
// SPDX-License-Identifier: GPL-3.0-or-later
// The Shortcuts window as a program. bin/mgem-shortcuts starts it.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings
import Mgem.Shortcuts

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: settings }

    ShortcutsWindow {
        id: window
        mode: WindowMode { values: settings.values }
        layouts: settings.values.stripLayouts
        onFinished: Qt.quit()
    }

    // Once the settings are read, which have the layouts.
    Component.onCompleted: Qt.callLater(begin)
    function begin() {
        const layout = Quickshell.env("MGEM_KEY_LAYOUT");
        if (layout)
            window.showLayout(layout);
    }

    // For bin/mgem-shortcuts, when it is started again.
    IpcHandler {
        target: "window"

        function layout(name: string): string {
            window.showLayout(name);
            return "ok";
        }
    }

    ProgramMenus { program: "mgem-shortcuts" }
}
