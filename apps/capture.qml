//@ pragma AppId mgem-capture
// SPDX-License-Identifier: GPL-3.0-or-later
// Lets the screens stand still while something is chosen on them, and ends with that. bin/mgem-screenshot starts it,
// with in MGEM_CAPTURE what is wanted: "part", "window", "screen" or "colour". What came of it is in files in the
// folder MGEM_WORK: "pixels.ppm" has the whole screen, and "part" on a line each its size, which part of it is wanted
// and the folder for that. A colour is in "colour": as #rrggbb, and on the next line in the form that is copied. With
// MGEM_KEEP it is kept too. With MGEM_RECORD something is only chosen, to be recorded: there are no pixels, and "part"
// has three lines more, the name of the screen, "yes" when the pointer is wanted, and the window, if it is one, as its
// id and what Parts.around returns. "problem" says why there is none, or why the colour could not be kept. When the
// person left it, there is "left". MGEM_FOR is what the program is called that has asked for it, if it was one, and is
// shown. "alive" changes every second, by which the script knows that this does not hang.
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

    // Whether it is chosen for a recording.
    readonly property bool recording: (Quickshell.env("MGEM_RECORD") ?? "") !== ""

    // The seconds before it.
    readonly property int delay: Number(Quickshell.env("MGEM_DELAY")) || 0

    // What the program is called that gets what is chosen, or empty. It says so itself, so it is not to be trusted.
    readonly property string asker: Quickshell.env("MGEM_FOR") ?? ""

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
    Answer { id: abandoned; path: root.work + "/left" }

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

    function leave() {
        abandoned.setText("\n");
        Qt.quit();
    }

    // \a window is the one that the part is of, or null.
    function take(screen: FrozenScreen, part: var, window: var) {
        if (!screen)
            return;
        if (recording) {
            const around = window ? [window.id].concat(Parts.around(window, settings.values.screenshotFrame,
                screen.devicePixelRatio, screen.size)) : [];
            chosen.setText([screen.size.join(","), part.join(","), CaptureFolder.path, screen.screen.name,
                settings.values.recordPointer ? "yes" : "no", around.join(",")].join("\n") + "\n");
            Qt.quit();
            return;
        }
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

    StillHands { id: still }

    // Over what it is chosen with, for another program. One's own key is followed by one's own choice, which waits for
    // nothing: this is not visible then, and gets no keys.
    component Asking: Asker {
        required property FrozenScreen frozenScreen
        readonly property bool seen: frozenScreen.drawn
        onSeenChanged: still.anew()
        visible: root.asker !== ""
        hands: still
        text: (root.wanted === "colour" ? qsTr("%1 asks for a colour from the screen.")
            : qsTr("%1 asks for a picture of the screen.")).arg(root.asker)
        onAbandoned: root.leave()
    }

    LazyLoader {
        id: freezing
        active: root.delay === 0

        FrozenScreens {
            id: screens
            pointer: settings.values.screenshotPointer
            dimmed: root.recording
            over: ({ part: chooser, colour: magnifier })[root.wanted] ?? null
            onClosed: why => root.close(why)
            onReady: {
                if (root.wanted === "screen") {
                    const one = screen(used);
                    root.take(one, [0, 0, one.size[0], one.size[1]], null);
                } else if (root.wanted === "window") {
                    const window = windows.find(window => window.used), one = screen(window?.screen ?? "");
                    const part = one ? Parts.ofWindow(window, settings.values.screenshotFrame, one.devicePixelRatio,
                        one.size) : null;
                    if (part)
                        root.take(one, part, window);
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
                    onAbandoned: root.leave()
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
                    Keys.forwardTo: [askingColour]
                    Asking { id: askingColour; frozenScreen: glass.frozenScreen; pixels: glass.pixels }
                }
            }

            readonly property Component chooser: Component {
                PartChooser {
                    id: parts
                    readonly property FrozenScreen frozenScreen: parent.frozen
                    // Nothing more is chosen while the pixels are written.
                    enabled: !taken
                    whole: root.asker === ""
                    property bool taken: false
                    screenName: frozenScreen.screen.name
                    size: frozenScreen.size
                    windows: screens.windows
                    framed: settings.values.screenshotFrame
                    pixels: PixelGrid { ratio: frozenScreen.devicePixelRatio }
                    onChosen: (part, window) => {
                        taken = true;
                        root.take(frozenScreen, part, window);
                    }
                    onAbandoned: root.leave()
                    Keys.forwardTo: [askingPart]
                    Asking { id: askingPart; frozenScreen: parts.frozenScreen; pixels: parts.pixels }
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
