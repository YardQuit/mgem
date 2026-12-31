//@ pragma AppId mgem-screenshot
// SPDX-License-Identifier: GPL-3.0-or-later
// The windows of the program for pictures of the screen. bin/mgem-screenshot starts it: with a picture, as a URI in
// MGEM_PICTURE, it is changed here, or played when it is a recording and MGEM_PLAY is set. Without one a small window
// asks what is to be a picture. The answer to that is in the file "wanted" in the folder MGEM_WORK, as "part 3" for one
// of a part after three seconds, or "part 3 record" for a recording.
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
    readonly property bool plays: (Quickshell.env("MGEM_PLAY") ?? "") !== ""
    readonly property string work: Quickshell.env("MGEM_WORK") ?? ""

    Settings { id: config }
    WindowMode { id: windowMode; values: config.values }

    LazyLoader {
        active: root.plays

        Scope {
            RecordingWindow {
                id: player
                mode: windowMode
                recording: root.picture
                folder: CaptureFolder.path
                work: root.work
                onFinished: Qt.quit()
            }
            ProgramMenus { program: "mgem-screenshot"; menus: player.menus }
        }
    }

    LazyLoader {
        active: root.picture !== "" && !root.plays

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
                onWanted: (what, moving) => {
                    answer.setText(`${what} ${config.values.screenshotDelay}${moving ? " record" : ""}\n`);
                    Qt.quit();
                }
                onFinished: Qt.quit()
            }
            ProgramMenus { program: "mgem-screenshot"; menus: start.menus }
        }
    }
}
