//@ pragma AppId mgem-pictures
// SPDX-License-Identifier: GPL-3.0-or-later
// The window with a picture, as a program. bin/mgem-pictures starts it.
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Pictures
import Mgem.Settings

ShellRoot {
    Settings { id: settings }
    Places { id: places }
    WindowMode { id: mode; values: settings.values }

    PictureWindow {
        id: window
        form: mode.form
        corner: mode.corner
        folder: Quickshell.env("MGEM_FOLDER") || places.pictures
        picture: Quickshell.env("MGEM_PICTURE") ?? ""
        // The home folder is the one for pictures where none is set, and has too much in it.
        deep: !Quickshell.env("MGEM_PICTURE") && folder !== places.home
        oneClick: settings.values.oneClick
        work: Quickshell.env("MGEM_WORK")
        smallWork: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/mgem/pictures"
        onWallpaperChosen: path => notice = settings.save({ wallpaper: path })
        onFinished: Qt.quit()
    }

    ProgramMenus {
        name: qsTr("Pictures")
        about: qsTr("Pictures shows pictures, all of a folder or one at a time.\n\n"
            + "A part of MGEM, The Modern Graphics Environment Manager.")
        menus: window.menus
    }
}
