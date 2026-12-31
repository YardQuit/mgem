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
    SmallPictures { id: small }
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
        smallWork: small.folder
        onPictureEdited: path => Quickshell.execDetached(["mgem-screenshot", path])
        onWallpaperChosen: path => notice = settings.save({ wallpaper: path })
        onFinished: Qt.quit()
    }

    ProgramMenus {
        program: "mgem-pictures"
        menus: window.menus
    }
}
