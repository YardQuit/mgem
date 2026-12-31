//@ pragma AppId mgem-files
// SPDX-License-Identifier: GPL-3.0-or-later
// The file window as a program. bin/mgem-files starts it.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Menus
import Mgem.Settings

ShellRoot {
    Settings { id: settings }
    WindowMode { id: mode; values: settings.values }

    FileWindow {
        id: window
        form: mode.form
        corner: mode.corner
        fileView: settings.values.fileView
        order: settings.values.fileOrder
        oneClick: settings.values.oneClick
        folder: Quickshell.env("MGEM_FOLDER")
        onOrderRequested: order => notice = settings.save({ fileOrder: order })
        onWallpaperChosen: path => notice = settings.save({ wallpaper: path })
        onPictureEdited: path => Quickshell.execDetached(["mgem-screenshot", path])
        onEjectRequested: folder => ejecting.createObject(window, { drive: Listing.driveOf(folder), folder: folder })
        onProgramWanted: (uris, failed) => openWith.ask(uris, failed)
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

    OpenWith {
        id: openWith
        parentWindow: window
        onRefused: reason => window.notice = reason
    }

    // mgem-shell does it, which knows what is still being done with the drive. The folder of a drive is taken away
    // once all is written. It is only looked at, since a program that reads it would keep the drive.
    Component {
        id: ejecting

        Process {
            id: job
            required property string drive
            required property string folder
            command: ["sh", "-c", 'mgem eject "$1" || exit 1; [ -n "$2" ] || exit 1
                for i in $(seq 600); do sleep 0.5; [ -d "$2" ] || exit 0; done; exit 1',
                "sh", folder, Listing.pathOf(drive)]
            running: true
            stderr: StdioCollector {
                onStreamFinished: if (text !== "") window.notice = text.trim().replace(/^mgem: /, "")
            }
            onExited: code => {
                if (code === 0 && Listing.driveOf(window.folder) === drive)
                    window.finished();
                destroy();
            }
        }
    }

    ProgramMenus {
        program: "mgem-files"
        menus: window.menus
    }
}
