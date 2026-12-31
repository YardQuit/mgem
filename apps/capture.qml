//@ pragma AppId mgem-capture
// SPDX-License-Identifier: GPL-3.0-or-later
// Lets the screens stand still while something is chosen on them, and ends with that. bin/mgem-screenshot starts it,
// with in MGEM_CAPTURE what is wanted: "part", "window", "screen" or "colour". What came of it is in files in the
// folder MGEM_WORK: "pixels.ppm" has the whole screen, and "part" on a line each its size, which part of it is wanted
// and the folder for that. A colour is in "colour": as #rrggbb, and on the next line in the form that is copied. With
// MGEM_KEEP it is kept too. "problem" says why there is none, or why the colour could not be kept. When it was left,
// there is nothing. "alive" changes every second, by which the script knows that this does not hang.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Capture
import Mgem.Picker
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
    Answer { id: picked; path: root.work + "/colour" }
    Answer { id: problem; path: root.work + "/problem" }

    Answer { id: alive; path: root.work + "/alive" }
    Timer {
        property int count: 0
        interval: 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: alive.setText(++count + "\n")
    }

    // Under the lock there is nobody to be told, and it says itself why there is no picture.
    function close(why: string) {
        const words = {
            password: qsTr("A password is asked for."),
            dim: qsTr("The screens are going off."),
            silent: qsTr("Hyprland does not say whether there may be one."),
            off: qsTr("Hyprland gives no picture of the screen.")
        }[why];
        if (words)
            fail(words);
        else
            Qt.quit();
    }

    function fail(text: string) {
        problem.setText(text + "\n");
        Qt.quit();
    }

    function take(screen: FrozenScreen, part: var) {
        if (!screen)
            return;
        // By this the script knows that something is chosen, before the pixels are there.
        chosen.setText([screen.size.join(","), part.join(","), CaptureFolder.path].join("\n") + "\n");
        screen.save(work + "/pixels.ppm", done => {
            if (!done) {
                fail(qsTr("The pixels of the screen could not be read."));
                return;
            }
            Qt.quit();
        });
    }

    function takeColour(colour: string) {
        if (Quickshell.env("MGEM_KEEP"))
            keeping.active = true;
        // One that cannot be kept is copied all the same.
        problem.setText(keeping.item?.save(palettes => Palettes.withColour(palettes, 0, colour, "")) ?? "");
        picked.setText(colour + "\n" + ColourForms.written(colour, settings.values.pickerForm) + "\n");
        Qt.quit();
    }

    Loader { id: keeping; active: false; sourceComponent: KeptColours {} }

    LazyLoader {
        id: freezing
        active: root.delay === 0

        FrozenScreens {
            id: screens
            pointer: settings.values.screenshotPointer
            over: ({ part: chooser, colour: magnifier })[root.wanted] ?? null
            onClosed: why => root.close(why)
            onReady: {
                if (root.wanted === "screen") {
                    const one = screen(used);
                    root.take(one, [0, 0, one.size[0], one.size[1]]);
                } else if (root.wanted === "window") {
                    const window = windows.find(window => window.used), one = screen(window?.screen ?? "");
                    const part = one ? Parts.ofWindow(window, settings.values.screenshotFrame, one.devicePixelRatio,
                        one.size) : null;
                    if (part)
                        root.take(one, part);
                    else
                        root.fail(qsTr("No window is in use on the screen."));
                }
            }

            readonly property Component magnifier: Component {
                Magnifier {
                    id: glass
                    readonly property FrozenScreen frozenScreen: parent.frozen
                    size: frozenScreen.size
                    used: frozenScreen.used
                    form: settings.values.pickerForm
                    pixels: PixelGrid { ratio: frozenScreen.devicePixelRatio }
                    onChosen: colour => root.takeColour(colour)
                    onAbandoned: Qt.quit()
                    // Its colours are read from the pixels as they are saved.
                    Component.onCompleted: {
                        const path = `${root.work}/${screens.begun.indexOf(frozenScreen.screen.name)}.ppm`;
                        frozenScreen.save(path, done => {
                            if (done)
                                glass.file = path;
                            else
                                root.fail(qsTr("The pixels of the screen could not be read."));
                        });
                    }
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
            onClosed: why => root.close(why)
        }
    }
}
