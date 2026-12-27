//@ pragma AppId mgem-ssh
// SPDX-License-Identifier: GPL-3.0-or-later
// The SSH window as a program. bin/mgem-ssh starts it.
import QtQuick
import Quickshell
import Mgem.Ssh
import Mgem.Settings

ShellRoot {
    // Dresses the window as the settings say.
    Settings {}

    SshWindow { onFinished: Qt.quit() }
}
