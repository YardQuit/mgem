//@ pragma AppId mgem-terminal
// SPDX-License-Identifier: GPL-3.0-or-later
// The terminal as a program. bin/mgem-terminal starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Programs
import Mgem.Settings
import Mgem.Terminal

ShellRoot {
    Settings { id: settings }
    WindowMode { id: mode; values: settings.values }

    TerminalWindow {
        form: mode.form
        corner: mode.corner
        command: (Quickshell.env("MGEM_TERMINAL_COMMAND") ?? "").split("\x1f").slice(0, -1)
        folder: Quickshell.env("PWD") ?? "/"
        palette: Colours.terminal(settings.colours)
        onFinished: Qt.quit()
    }
}
