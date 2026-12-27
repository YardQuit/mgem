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
        id: window
        form: mode.form
        corner: mode.corner
        fileView: settings.values.fileView
        oneClick: settings.values.oneClick
        folder: Quickshell.env("MGEM_FOLDER")
        onWallpaperChosen: path => notice = settings.save({ wallpaper: path })
        // A copy goes on without the window, which comes back if something is to be said.
        property bool leaving: false
        function leave() {
            if (leaving && !busy && notice === "")
                Qt.quit();
        }
        onFinished: {
            leaving = true;
            notice = "";
            visible = false;
            leave();
        }
        onBusyChanged: Qt.callLater(leave)
        onNoticeChanged: {
            if (leaving && notice !== "") {
                leaving = false;
                visible = true;
            }
        }
    }
}
