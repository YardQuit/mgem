//@ pragma AppId mgem-users
// SPDX-License-Identifier: GPL-3.0-or-later
// The Users window as a program. bin/mgem-users starts it.
import QtQuick
import Quickshell
import Mgem.Users
import Mgem.Settings

ShellRoot {
    // Dresses the window as the settings say.
    Settings {}

    UsersWindow { onFinished: Qt.quit() }
}
