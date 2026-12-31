//@ pragma AppId mgem-screenshot
// SPDX-License-Identifier: GPL-3.0-or-later
// The small window that asks what is to be a picture. bin/mgem-screenshot starts it. The answer is in the file "wanted" in
// the folder MGEM_WORK, as "part 3" for one of a part after three seconds.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Screenshot
import Mgem.Settings

ShellRoot {
    id: root

    readonly property string work: Quickshell.env("MGEM_WORK") ?? ""

    Settings { id: config }
    WindowMode { id: windowMode; values: config.values }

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
