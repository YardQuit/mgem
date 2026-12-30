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

    // The colours of code, by day and by night, in the form that KDE's library reads them in. It does so once, so a
    // window keeps the hues of the theme that was in use when it was opened.
    component Code: GeneratedFile {
        required property bool night
        name: `code/org.kde.syntax-highlighting/themes/mgem-${night ? "dark" : "light"}.theme`
        // Not a binding: reading a theme changes what it reads by.
        text: ""
        function make() {
            text = CodeTheme.file(night ? "MGEM dark" : "MGEM light", settings.themeColours(night, ""));
        }
        Component.onCompleted: make()
        property Connections follow: Connections {
            target: settings
            function onColoursChanged() { make(); }
        }
    }
    Code { night: false }
    Code { night: true }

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
        program: "mgem-text"
        menus: window.menus
    }
}
