//@ pragma AppId mgem-capture
// SPDX-License-Identifier: GPL-3.0-or-later
// Lets the screens stand still while something is chosen on them, and ends with that. bin/mgem-screenshot starts it, with
// in MGEM_CAPTURE what is wanted: "part", "window" or "screen". What came of it is in files in the folder MGEM_WORK:
// "pixels.ppm" has the whole screen, and "part" which part of it and on the next line the folder for it, or "problem" says why there is none. When it was left,
// there is nothing.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Capture
import Mgem.Screenshot
import Mgem.Settings
import Mgem.Toolkit

ShellRoot {
    id: root

    readonly property string wanted: Quickshell.env("MGEM_CAPTURE") ?? ""
    readonly property string work: Quickshell.env("MGEM_WORK") ?? ""

    // The seconds before it.
    readonly property int delay: Number(Quickshell.env("MGEM_DELAY")) || 0

    Settings { id: settings }

    component Answer: FileView {
        blockWrites: true
        atomicWrites: false
        preload: false
        onSaveFailed: Qt.exit(1)
    }
    Answer { id: chosen; path: root.work + "/part" }
    Answer { id: problem; path: root.work + "/problem" }

    function fail(text: string) {
        problem.setText(text + "\n");
        Qt.quit();
    }

    function take(screen: FrozenScreen, part: var) {
        if (!screen)
            return;
        screen.save(work + "/pixels.ppm", done => {
            if (!done) {
                fail(qsTr("The pixels of the screen could not be read"));
                return;
            }
            chosen.setText(part.join(",") + "\n" + CaptureFolder.path + "\n");
            Qt.quit();
        });
    }

    LazyLoader {
        id: freezing
        active: root.delay === 0

        FrozenScreens {
            id: screens
            pointer: settings.values.screenshotPointer
            over: root.wanted === "part" ? chooser : null
            onClosed: Qt.quit()
            onReady: {
                if (root.wanted === "screen") {
                    const one = screen(used);
                    root.take(one, [0, 0, one.size[0], one.size[1]]);
                } else if (root.wanted === "window") {
                    const window = windows.find(window => window.used), one = screen(window?.screen ?? "");
                    const part = one ? Parts.ofWindow(window, settings.values.screenshotFrame, one.devicePixelRatio, one.size) : null;
                    if (part)
                        root.take(one, part);
                    else
                        root.fail(qsTr("No window is in use on the screen"));
                }
            }

            readonly property Component chooser: Component {
                PartChooser {
                    readonly property FrozenScreen frozenScreen: parent.frozen
                    // Nothing more is chosen while the pixels are written.
                    enabled: !taken
                    property bool taken: false
                    screenName: frozenScreen.screen.name
                    size: frozenScreen.size
                    windows: screens.windows
                    framed: settings.values.screenshotFrame
                    pixels: PixelGrid { ratio: frozenScreen.devicePixelRatio }
                    onChosen: part => {
                        taken = true;
                        root.take(frozenScreen, part);
                    }
                    onAbandoned: Qt.quit()
                }
            }
        }
    }

    LazyLoader {
        active: root.delay > 0

        Countdown {
            seconds: root.delay
            onOver: freezing.active = true
            onClosed: Qt.quit()
        }
    }
}
