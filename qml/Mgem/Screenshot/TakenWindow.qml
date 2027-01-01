// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import Mgem.Files
import Mgem.Menus
import Mgem.Toolkit

/*!
    A window that shows a picture or a recording that was just taken, or the newest one, and asks what is to become of
    it. One that was just taken is nowhere but in memory until it is saved, and goes with the program.
*/
SmallWindow {
    id: win

    /*! The path of the file. */
    required property string file
    /*! Where it is saved, or empty while it is not. */
    property string place
    /*! Whether it is the newest one of before, so that one can go back to the window that asks. */
    property bool latest: false
    /*! What there is to say of it, such as what ended a recording. */
    property string words: place !== "" ? qsTr("Saved in Screenshots") : ""
    /*! The path of the folder that it is saved in. */
    required property string folder
    /*! The path of a folder in memory for what is read. */
    required property string work

    /*! The picture is to be changed. The window is not visible until \l edited is called. */
    signal editWanted
    /*! It is not wanted, but another one like it. */
    signal againWanted
    /*! The window that asks is wanted again. */
    signal backWanted
    /*! The window is done with, and with it what is not saved. */
    signal finished

    /*! Whether it is a recording. */
    readonly property bool moving: file.endsWith(".gif")
    // Whether what is seen here can be pasted.
    property bool copied: false
    property bool failed: false
    // Whether it goes when it is saved.
    property bool leaving: false
    // What can be done now, by a button or in the menu.
    readonly property bool idle: !job.running
    readonly property bool savable: idle && place === ""
    readonly property bool editable: idle && !moving && (view.item?.measure ?? "") !== ""

    /*! Shows a text, as one about something \a wrong or not. */
    function say(text: string, wrong: bool) {
        words = text;
        failed = wrong;
    }

    function edit() {
        visible = false;
        editWanted();
    }

    /*!
        The editor is done with the picture. What it has \a saved is at that path, and else empty; \a changed is whether
        the picture itself is another one now.
    */
    function edited(saved: string, changed: bool) {
        if (saved !== "") {
            place = saved;
            say(qsTr("Saved in Screenshots"), false);
        } else if (changed) {
            copied = false;
            say(qsTr("Changed"), false);
        }
        visible = true;
    }

    function save() {
        if (savable)
            job.begin("save", false);
    }

    /*! Copies it. A recording is copied as a file, so it has to be saved first. */
    function copy() {
        if (idle)
            job.begin(moving && place === "" ? "save" : "copy", true);
    }

    function close() {
        if (!idle) {
            leaving = true;
        } else if (place === "" && !copied) {
            visible = true;
            asking.visible = true;
        } else {
            finished();
        }
    }

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu]

    title: qsTr("Screenshot")
    implicitWidth: pixels.snap(Theme.fontSize * 36)
    implicitHeight: pixels.snap(Math.min(Theme.fontSize * 2 + 362, room.height))
    onCloseRequested: close()
    // Closed from outside, such as by a key of the desktop. It comes back when it has to ask.
    onClosed: {
        visible = false;
        Qt.callLater(close);
    }

    // The editor has the keys while the window is not there.
    component Key: Shortcut { enabled: win.visible }
    Key { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: win.close() }
    Key { sequences: [StandardKey.Back]; onActivated: if (win.latest && win.idle) win.backWanted() }
    Key { sequences: [StandardKey.Save]; onActivated: win.save() }
    Key { sequences: [StandardKey.Copy]; onActivated: win.copy() }
    Shortcut {
        sequences: ["Return", "Enter"]
        autoRepeat: false
        enabled: win.visible && !Array.from(left.children).concat(Array.from(right.children)).some(button => button.activeFocus)
        onActivated: if (win.place === "") win.save(); else win.close()
    }

    Process {
        id: job
        property string doing
        property bool copies
        // What is said when all is done.
        property string done

        function begin(what: string, thenCopy: bool) {
            doing = what;
            copies = thenCopy;
            done = "";
            win.say(what === "save" ? qsTr("Saving...") : qsTr("Copying..."), false);
            command = ["/usr/libexec/mgem-keep-picture"].concat(what === "save" ? ["save", win.folder, win.file]
                : ["copy", win.place || win.file]);
            running = true;
        }

        function next(code: int) {
            const told = problem.text.trim();
            if (code) {
                win.leaving = false;
                // It may have been closed from outside meanwhile.
                win.visible = true;
                win.say((done ? done + ". " : "") + (doing === "save" ? qsTr("Not saved: %1").arg(told)
                    : told.charAt(0).toUpperCase() + told.slice(1)), true);
                return;
            }
            if (doing === "save") {
                win.place = where.text.replace(/\n$/, "");
                done = qsTr("Saved in Screenshots");
                if (copies) {
                    doing = "copy";
                    command = ["/usr/libexec/mgem-keep-picture", "copy", win.place];
                    running = true;
                    return;
                }
            } else {
                win.copied = true;
                done = done ? qsTr("Saved in Screenshots and copied") : qsTr("Copied");
            }
            win.say(done, false);
            if (win.leaving)
                win.finished();
        }

        stdout: StdioCollector { id: where }
        stderr: StdioCollector { id: problem }
        onExited: code => Qt.callLater(next, code)
    }

    component Choice: Button { pixels: win.pixels }
    // Buttons beside each other, and below where there is no room.
    component Choices: Flow {
        readonly property real wanted: Array.from(children).filter(button => button.visible)
            .reduce((sum, button) => sum + button.width + spacing, -spacing)
        width: Math.min(wanted, rest.width)
        spacing: 8
    }

    LeastHeight {
        id: page
        anchors.fill: parent
        focus: true
        least: rest.height + 118

        // A place of one size for every picture, so that the buttons stay where they are.
        Rectangle {
            id: box
            x: 18
            y: 18
            width: parent.width - 36
            height: win.pixels.snap(rest.y - 12 - y)
            color: "transparent"
            border.width: win.pixels.line
            border.color: Qt.alpha(Theme.ink, 0.2)

            // Read again when the editor has had it.
            Loader {
                id: view
                anchors.fill: parent
                active: win.visible
                sourceComponent: TakenView {
                    file: win.moving ? win.file : win.place || win.file
                    // One that was just taken is this person's alone.
                    guarded: win.file === win.place
                    folder: win.file.replace(/\/[^/]*$/, "")
                    work: win.work
                    margin: 4
                    pixels: win.pixels
                }
            }
        }

        Item {
            id: rest
            readonly property bool wide: left.wanted + right.wanted + 24 <= width
            x: 18
            y: win.pixels.snap(parent.height - height - 18)
            width: parent.width - 36
            height: buttons.y + buttons.height

            Label {
                id: measure
                width: parent.width
                text: view.item?.measure || (view.item?.problem ? "" : qsTr("Reading..."))
                color: Theme.dim
                font.pixelSize: Theme.smallFontSize
                elide: Text.ElideRight
            }
            Label {
                id: told
                readonly property bool beside: measure.implicitWidth + 16 + implicitWidth <= parent.width
                x: beside ? win.pixels.snap(parent.width - implicitWidth) : 0
                y: beside ? 0 : win.pixels.snap(measure.height + 4)
                width: parent.width
                text: win.words
                visible: text !== ""
                color: win.failed ? Theme.error : Theme.ink
                font.pixelSize: Theme.smallFontSize
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
            Item {
                id: buttons
                y: win.pixels.snap((told.visible ? Math.max(measure.height, told.y + told.height) : measure.height) + 17)
                width: parent.width
                height: (rest.wide ? 0 : right.y) + right.height

                Choices {
                    id: left
                    Choice {
                        visible: win.latest
                        text: qsTr("Back")
                        enabled: win.idle
                        onClicked: win.backWanted()
                    }
                    Choice {
                        visible: win.place === ""
                        text: qsTr("Cancel")
                        enabled: win.idle
                        onClicked: win.finished()
                    }
                    Choice {
                        text: win.moving ? qsTr("Record again") : qsTr("Take again")
                        enabled: win.idle
                        onClicked: win.againWanted()
                    }
                }
                Choices {
                    id: right
                    x: win.pixels.snap(parent.width - width - 3)
                    y: rest.wide ? 0 : win.pixels.snap(left.height + 11)
                    Choice {
                        visible: !win.moving
                        text: qsTr("Edit")
                        enabled: win.editable
                        onClicked: win.edit()
                    }
                    Choice {
                        text: qsTr("Copy")
                        enabled: win.idle
                        onClicked: win.copy()
                    }
                    Choice {
                        // The newest is saved from the start.
                        visible: !win.latest
                        text: qsTr("Save")
                        primary: win.place === ""
                        enabled: win.savable
                        onClicked: win.save()
                    }
                    Choice {
                        visible: win.place !== ""
                        text: qsTr("Close")
                        primary: true
                        onClicked: win.close()
                    }
                }
            }
        }
    }

    Question {
        id: asking
        parentWindow: win
        title: win.title
        text: win.moving ? qsTr("This recording is neither saved nor copied.")
            : qsTr("This picture is neither saved nor copied.")
        answer: qsTr("Save")
        back: qsTr("Back")
        other: qsTr("Throw away")
        onAnswered: { win.leaving = true; win.save(); }
        onOthered: win.finished()
    }

    AppMenu {
        id: fileMenu
        title: qsTr("File")
        MenuItem { text: qsTr("Save"); keys: "^S"; enabled: win.savable; onTriggered: win.save() }
        MenuItem { text: qsTr("Copy"); keys: "^C"; enabled: win.idle; onTriggered: win.copy() }
        MenuItem { text: qsTr("Edit"); present: !win.moving; enabled: win.editable; onTriggered: win.edit() }
        MenuItem {
            text: win.moving ? qsTr("Record again") : qsTr("Take again")
            enabled: win.idle
            onTriggered: win.againWanted()
        }
        MenuItem { text: qsTr("Back"); present: win.latest; enabled: win.idle; onTriggered: win.backWanted() }
        MenuItem { line: true }
        MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.close() }
    }
}
