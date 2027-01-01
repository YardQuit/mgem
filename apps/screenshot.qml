//@ pragma AppId mgem-screenshot
// SPDX-License-Identifier: GPL-3.0-or-later
// The windows of the program for pictures of the screen. bin/mgem-screenshot starts it: with a picture, as a URI in
// MGEM_PICTURE and its content type in MGEM_TYPE, it is changed here, or played when it is a recording and MGEM_PLAY is
// set. Without one a small window asks what is to be a picture. The answer to that is in the file "wanted" in the
// folder MGEM_WORK, as "part 3" for one of a part after three seconds, or "part 3 record" for a recording. With that the
// program ends, and is started again with the answer in MGEM_WANTED, the path of what was taken in MGEM_TAKEN, and in
// MGEM_SAID what there is to say: why it is nothing, or what ended a recording. The file "saved" in MGEM_WORK says that
// it is saved, so that the script need not show it again if this fails.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Capture
import Mgem.Files
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Screenshot
import Mgem.Settings

ShellRoot {
    id: root

    // Loaded again when an update replaces a file, it would not know what was saved, nor what was drawn.
    settings.watchFiles: false

    readonly property string picture: Quickshell.env("MGEM_PICTURE") ?? ""
    readonly property bool plays: (Quickshell.env("MGEM_PLAY") ?? "") !== ""
    readonly property string work: Quickshell.env("MGEM_WORK") ?? ""
    readonly property string said: Quickshell.env("MGEM_SAID") ?? ""

    // What is to be taken, as it was chosen the last time while the program is in use.
    readonly property var wanted: (Quickshell.env("MGEM_WANTED") || "part 0").split(" ")
    property string what: wanted[0]
    property bool moving: wanted[2] === "record"

    // What is shown of it: the path of the file, and that where it is saved.
    property string taken: Quickshell.env("MGEM_TAKEN") ?? ""
    property string place: ""
    // Whether it is the newest of before, from which one can go back.
    property bool latest: false
    // Why nothing came of it is not said again after that.
    property string trouble: said

    Settings { id: config }
    WindowMode { id: windowMode; values: config.values }

    function take() {
        answer.setText(`${what} ${config.values.screenshotDelay}${moving ? " record" : ""}\n`);
    }

    // From the newest to the window that asks.
    function back() {
        latest = false;
        taken = place = "";
    }

    // The picture is shown again, once the editor has gone.
    function edited(saved: string, changed: bool) {
        editor.path = "";
        result.item.edited(saved, changed);
    }

    // For bin/mgem-screenshot, when it is started again.
    IpcHandler {
        target: "window"

        function front(): string {
            const window = editor.item ?? result.item ?? start.item;
            window?.contentItem.Window.window?.requestActivate();
            return window ? "ok" : "";
        }
    }

    FileView {
        id: answer
        path: root.work + "/wanted"
        preload: false
        onSaved: Qt.quit()
        onSaveFailed: (result.item ?? start.item).say(qsTr("There is no room left in memory."), true)
    }

    FileView { id: mark; path: root.work + "/saved"; preload: false }

    ProgramMenus {
        program: "mgem-screenshot"
        menus: (editor.item ?? player.item ?? result.item ?? start.item)?.menus ?? []
    }

    LazyLoader {
        id: player
        active: root.plays

        RecordingWindow {
            mode: windowMode
            recording: root.picture
            folder: CaptureFolder.path
            work: root.work
            onFinished: Qt.quit()
        }
    }

    LazyLoader {
        id: editor
        // The path of the picture that is changed for the other window, or empty.
        property string path: ""
        active: root.picture !== "" && !root.plays || path !== ""

        EditorWindow {
            form: windowMode.form
            corner: windowMode.corner
            picture: editor.path === "" ? root.picture : Listing.uriOf(editor.path)
            type: editor.path === "" ? Quickshell.env("MGEM_TYPE") ?? "" : "image/png"
            held: editor.path !== "" && editor.path !== result.item.place
            folder: CaptureFolder.path
            work: root.work
            onFinished: (saved, changed) => {
                if (editor.path === "") {
                    Qt.quit();
                    return;
                }
                Qt.callLater(root.edited, saved, changed);
            }
        }
    }

    LazyLoader {
        id: result
        active: root.taken !== ""

        TakenWindow {
            mode: windowMode
            file: root.taken
            place: root.place
            words: root.place !== "" ? qsTr("Saved in Screenshots") : root.said
            folder: CaptureFolder.path
            work: root.work
            latest: root.latest
            onPlaceChanged: if (place !== "") mark.setText("\n")
            onEditWanted: editor.path = place || file
            onAgainWanted: root.take()
            onBackWanted: Qt.callLater(root.back)
            onFinished: Qt.quit()
        }
    }

    LazyLoader {
        id: start
        active: root.picture === "" && root.taken === ""

        StartWindow {
            id: startWindow
            mode: windowMode
            settings: config
            what: root.what
            moving: root.moving
            trouble: root.trouble === "" ? "" : (root.moving ? qsTr("No recording: %1") : qsTr("No picture: %1")).arg(root.trouble)
            onWhatChanged: root.what = what
            onMovingChanged: root.moving = moving
            onWanted: root.take()
            onLastWanted: path => {
                root.trouble = "";
                root.latest = true;
                root.place = path;
                root.taken = path;
            }
            onFinished: Qt.quit()

            readonly property Process looking: Process {
                running: true
                command: ["/usr/libexec/mgem-keep-picture", "last", CaptureFolder.path]
                stdout: StdioCollector {
                    onStreamFinished: [startWindow.lastPicture, startWindow.lastRecording] = text.split("\n")
                }
            }
        }
    }
}
