//@ pragma AppId mgem-text
// SPDX-License-Identifier: GPL-3.0-or-later
// The window with a text, as a program. bin/mgem-text starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings
import Mgem.Text

ShellRoot {
    Settings { id: settings }
    WindowMode { id: mode; values: settings.values }

    TextWindow {
        id: window
        form: mode.form
        corner: mode.corner
        file: Quickshell.env("MGEM_TEXT") ?? ""
        wrap: settings.values.textWrap
        numbers: settings.values.textNumbers
        onChanged: changes => notice = settings.save(changes)
        onAnotherAsked: uri => Quickshell.execDetached(["mgem-text", uri])
        onFinished: Qt.quit()
    }

    ProgramMenus {
        name: qsTr("Text")
        about: qsTr("Text writes and changes texts.\n\nA part of MGEM, The Modern Graphics Environment Manager.")
        menus: window.menus
    }
}
