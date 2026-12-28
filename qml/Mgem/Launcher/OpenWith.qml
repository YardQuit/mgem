// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.Toolkit
import "ProgramRules.js" as ProgramRules

/*! A window to choose the program that files are opened with. Nothing is read before \l ask. */
Scope {
    id: root

    /*! The window that it stands in front of, if there is one. */
    property var parentWindow: null

    /*! The files were not opened, or not all that was wanted was done. \a reason is a sentence. */
    signal refused(reason: string)

    property var uris: []
    property bool failed: false

    /*!
        Asks for a program for the files \a uris. When the usual way to open them has \a failed, it asks
        only if that is because no program is known for them.
    */
    function ask(uris: var, failed: bool) {
        // One that is there already is about other files.
        end();
        root.failed = failed;
        root.uris = uris;
    }

    function end() {
        uris = [];
    }

    function refuse(reason: string) {
        end();
        refused(reason);
    }

    function kinds(words: var): var {
        return ["bash", Listing.pathOf(Qt.resolvedUrl("kinds.sh").toString()), ...words];
    }

    // It goes on when the window is gone.
    Component {
        id: keeper

        Process {
            id: keeping
            required property string type
            required property string program
            command: root.kinds(["keep", type, program])
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    if (ProgramRules.kind(text).usual !== keeping.program)
                        root.refused(qsTr("The program is not the usual one for this kind of file yet. A mgem-mimeapps.list or "
                            + "hyprland-mimeapps.list in ~/.config may go before that choice."));
                    keeping.destroy();
                }
            }
        }
    }

    LazyLoader {
        active: root.uris.length > 0

        Scope {
            id: asking

            // What the files are, once that is known.
            property var kind: null
            readonly property bool settled: kind !== null && list.loaded
            readonly property var programs: !settled ? [] : ProgramRules.openers(list.items, kind)
                .map(item => item.usual ? Object.assign({}, item, { detail: qsTr("The usual one") }) : item)
            property bool always: false

            onSettledChanged: {
                if (kind.type === "") {
                    root.refuse(kind.mixed ? qsTr("These files are not all of one kind.")
                        : qsTr("Cannot be opened. It may be gone, or there is no way to reach it now."));
                } else if (root.failed && kind.usual !== "") {
                    // GIO knows few terminals, so it may be only that which failed.
                    const usual = list.items.find(item => item.value === kind.usual);
                    if (usual?.terminal)
                        open(usual.value);
                    else
                        root.refuse(qsTr("Cannot be opened with %1, the usual program for this kind of file.")
                            .arg(usual?.name ?? Listing.shown(kind.usual)));
                } else {
                    win.visible = true;
                }
            }

            function open(id: string) {
                if (!list.start(id, root.uris)) {
                    root.refuse(qsTr("This program is not there any more."));
                    return;
                }
                if (always)
                    keeper.createObject(root, { type: kind.type, program: id });
                root.end();
            }

            ProgramList { id: list }

            Process {
                command: root.kinds(["of", ...root.uris])
                running: true
                stdout: StdioCollector { onStreamFinished: asking.kind = ProgramRules.kind(text) }
            }

            FrameWindow {
                id: win

                parentWindow: root.parentWindow
                title: qsTr("Open with")
                form: Frame.Accessory
                // When it comes by itself, it is first seen whether it has to.
                visible: !root.failed
                implicitWidth: pixels.snap(Theme.fontSize * 40)
                implicitHeight: foot.y + foot.height + Theme.fontSize + 14 + 18
                minimumSize: Qt.size(implicitWidth, implicitHeight)
                maximumSize: minimumSize
                onCloseRequested: root.end()
                // Closed from outside, such as by a key of the desktop.
                onClosed: root.end()
                onVisibleChanged: if (visible) finder.takeFocus()
                Component.onCompleted: finder.takeFocus()

                Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: root.end() }

                Label {
                    id: about
                    objectName: "about"
                    x: 18
                    y: 18
                    width: parent.width - 36
                    text: root.uris.length === 1 ? Listing.shown(Listing.nameOf(root.uris[0])) : qsTr("%1 files").arg(root.uris.length)
                    elide: Text.ElideMiddle
                    font.bold: true
                }
                Label {
                    id: words
                    objectName: "words"
                    x: 18
                    y: win.pixels.snap(about.y + about.height + 6)
                    width: parent.width - 36
                    // It keeps its height, so that the list does not jump when the files are read.
                    height: Theme.fontSize * 2.8
                    text: !asking.settled ? qsTr("Reading...")
                        : [qsTr("Kind of file: %1.").arg(Listing.shown(asking.kind.name)),
                            asking.kind.program ? qsTr("This may be a program. Whoever is chosen here may start it.")
                                : asking.kind.usual === "" ? qsTr("No program is known for it.") : ""].join("\n")
                    elide: Text.ElideRight
                    maximumLineCount: 2
                }

                ProgramFinder {
                    id: finder
                    y: win.pixels.snap(words.y + words.height + 12)
                    width: parent.width
                    height: implicitHeight
                    pixels: win.pixels
                    twice: true
                    edge: 18
                    programs: asking.programs
                    parting: asking.programs.filter(item => item.fits).length
                    // Return that was meant for something else is not to open an unknown file in just any program.
                    eager: parting > 0
                    empty: asking.settled ? qsTr("No program that opens files is installed.") : qsTr("Reading...")
                    onChosen: id => asking.open(id)
                }

                Rectangle { y: finder.y + finder.height; width: parent.width; height: win.pixels.line; color: Theme.ink }

                Button {
                    id: foot
                    objectName: "always"
                    x: 21
                    y: win.pixels.snap(finder.y + finder.height + 16)
                    visible: asking.programs.length > 0 && !asking.kind.program
                    text: qsTr("Always open this kind of file so")
                    checked: asking.always
                    pixels: win.pixels
                    onClicked: asking.always = !asking.always
                }
                Button {
                    objectName: "cancel"
                    x: ok.x - width - 14
                    y: foot.y
                    text: qsTr("Cancel")
                    pixels: win.pixels
                    onClicked: root.end()
                }
                Button {
                    id: ok
                    objectName: "ok"
                    x: win.pixels.snap(parent.width - width - 21)
                    y: foot.y
                    text: qsTr("Open")
                    primary: true
                    enabled: finder.lit
                    pixels: win.pixels
                    onClicked: finder.choose()
                }
            }
        }
    }
}
