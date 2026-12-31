// SPDX-License-Identifier: GPL-3.0-or-later
// The terminal as a program. bin/mgem-terminal starts it, and says what to run and by which name it is known.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings
import Mgem.Toolkit
import Mgem.Terminal

ShellRoot {
    Settings { id: settings }
    WindowMode { id: mode; values: settings.values }

    TerminalWindow {
        id: window
        form: mode.form
        corner: mode.corner
        command: Array.from({ length: Number(Quickshell.env("MGEM_TERMINAL_COUNT")) },
            (_, index) => Quickshell.env(`MGEM_TERMINAL_${index + 1}`) ?? "")
        folder: Quickshell.env("PWD") ?? "/"
        name: Quickshell.env("MGEM_TERMINAL_TITLE") ?? ""
        hold: Quickshell.env("MGEM_TERMINAL_HOLD") === "1"
        remoteTag: settings.values.terminalRemote
        fontFamily: settings.values.terminalFont || settings.values.font
        fontSize: settings.values.terminalFontSize || settings.values.fontSize
        colours: Palette.terminal(settings.colours)
        onAnotherAsked: Quickshell.execDetached(["mgem-terminal"])
        onFinished: Qt.quit()
        // As Quickshell itself ends when it cannot start. "mgem terminal" takes another terminal if nothing was run.
        onUndrawable: reason => {
            console.error("The window of the terminal cannot be drawn: " + reason);
            Qt.exit(255);
        }
    }

    ProgramMenus {
        program: "mgem-terminal"
        menus: window.menus
    }
}
