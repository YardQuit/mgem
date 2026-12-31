//@ pragma AppId mgem-screenshot
// SPDX-License-Identifier: GPL-3.0-or-later
// The windows of the program for pictures of the screen. bin/mgem-screenshot starts it: with a picture, as a URI in
// MGEM_PICTURE, it is changed here, and without one a small window asks what is to be a picture. The answer to that is
// in the file "wanted" in the folder MGEM_WORK, as "part 3" for one of a part after three seconds.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Capture
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Screenshot
import Mgem.Settings

ShellRoot {
    id: root

    readonly property string picture: Quickshell.env("MGEM_PICTURE") ?? ""
    readonly property string work: Quickshell.env("MGEM_WORK") ?? ""

    Settings { id: config }
    WindowMode { id: windowMode; values: config.values }

    LazyLoader {
        active: root.picture !== ""

        Scope {
            EditorWindow {
                id: editor
                form: windowMode.form
                corner: windowMode.corner
                picture: root.picture
                folder: CaptureFolder.path
                work: root.work
                onFinished: Qt.quit()
            }
            ProgramMenus { program: "mgem-screenshot"; menus: editor.menus }
        }
    }

    LazyLoader {
        active: root.picture === ""

        Scope {
            FileView {
                id: answer
                path: root.work + "/wanted"
                preload: false
                blockWrites: true
            }
            ShortcutList { id: shortcuts }
            StartWindow {
                id: start
                mode: windowMode
                settings: config
                keys: shortcuts.saved.lists
                onWanted: what => {
                    answer.setText(`${what} ${config.values.screenshotDelay}\n`);
                    Qt.quit();
                }
                onFinished: Qt.quit()
            }
            ProgramMenus { program: "mgem-screenshot"; menus: start.menus }
        }
    }
}
