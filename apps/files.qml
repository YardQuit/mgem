//@ pragma AppId mgem-files
// SPDX-License-Identifier: GPL-3.0-or-later
// The file window as a program. bin/mgem-files starts it.
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Settings

ShellRoot {
    Settings {}

    FileWindow {
        folder: Quickshell.env("MGEM_FOLDER")
        onFinished: Qt.quit()
    }
}
