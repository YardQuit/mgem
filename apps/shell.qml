//@ pragma AppId mgem-shell
// SPDX-License-Identifier: GPL-3.0-or-later
// The part of MGEM that runs as long as the session. bin/mgem-shell starts it, and
// bin/mgem asks it for things.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Hyprland
import Mgem.Settings

ShellRoot {
    Settings { id: settings }

    HyprlandLook {
        values: settings.values
        colours: settings.colours
    }

    IpcHandler {
        target: "settings"

        // Returns "ok", or why it cannot be done.
        function setTheme(id: string): string {
            return Look.isThemeId(id) ? settings.save({ theme: id }) || "ok" : "That is no name of a theme.";
        }
    }
}
