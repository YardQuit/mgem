//@ pragma AppId mgem-control
// SPDX-License-Identifier: GPL-3.0-or-later
// The part of the Control Panel that puts back usual settings, as a program: "mgem-control --usual" starts it.
// It takes only light or dark mode from the settings, so that it can be seen and read whatever they are.
import QtQuick
import Quickshell
import Mgem.Control
import Mgem.Settings

ShellRoot {
    Settings { modeOnly: true }
    UsualWindow { onFinished: Qt.quit() }
}
