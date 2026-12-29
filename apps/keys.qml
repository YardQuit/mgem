//@ pragma AppId mgem-keys
// SPDX-License-Identifier: GPL-3.0-or-later
// The Keys window as a program. bin/mgem-keys starts it.
import QtQuick
import Quickshell
import Mgem.Keys
import Mgem.Settings

ShellRoot {
    // Dresses the window as the settings say.
    Settings { id: config }

    KeysWindow {
        settings: config
        onFinished: Qt.quit()
    }
}
