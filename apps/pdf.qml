//@ pragma AppId mgem-pdf
// SPDX-License-Identifier: GPL-3.0-or-later
// The window with a PDF, as a program. bin/mgem-pdf starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Pdf
import Mgem.Settings

ShellRoot {
    Settings { id: settings }
    WindowMode { id: mode; values: settings.values }

    PdfWindow {
        id: window
        form: mode.form
        corner: mode.corner
        path: Quickshell.env("MGEM_PDF") ?? ""
        work: Quickshell.env("MGEM_WORK")
        onAnotherAsked: uri => Quickshell.execDetached(["mgem-pdf", uri])
        onFinished: Qt.quit()
    }

    ProgramMenus {
        name: qsTr("PDF")
        about: qsTr("PDF shows documents. Text can be found and copied, forms filled in, and pages moved, turned "
            + "and taken out. Each document is read in a sandbox.\n\n"
            + "A part of MGEM, The Modern Graphics Environment Manager.")
        menus: window.menus
    }
}
