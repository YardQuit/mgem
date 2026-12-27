//@ pragma AppId mgem-pictures
// SPDX-License-Identifier: GPL-3.0-or-later
// The window with a picture, as a program. bin/mgem-pictures starts it.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Pictures
import Mgem.Settings

ShellRoot {
    Settings { id: settings }
    WindowMode { id: mode; values: settings.values }

    PictureWindow {
        form: mode.form
        corner: mode.corner
        folder: Quickshell.env("MGEM_FOLDER")
        picture: Quickshell.env("MGEM_PICTURE") ?? ""
        work: Quickshell.env("MGEM_WORK")
        onWallpaperChosen: path => notice = settings.save({ wallpaper: path })
        onFinished: Qt.quit()
    }
}
