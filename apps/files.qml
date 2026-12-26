//@ pragma AppId mgem-files
// SPDX-License-Identifier: GPL-3.0-or-later
// The file window as a program. bin/mgem-files starts it.
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Hyprland
import Mgem.Settings

ShellRoot {
    Settings { id: settings }
    WindowMode { id: mode; values: settings.values }

    FileWindow {
        form: mode.form
        corner: mode.corner
        folder: Quickshell.env("MGEM_FOLDER")
        onWallpaperChosen: path => notice = settings.save({ wallpaper: path })
        onFinished: Qt.quit()
    }
}
