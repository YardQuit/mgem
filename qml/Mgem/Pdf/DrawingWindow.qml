// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Toolkit
import "Drawing.js" as Drawing

/*!
    A small window to draw one's signature in, with the mouse, a pen or a finger. It is kept for the next time only when
    the person says so, in a file that nobody else can read, and can be forgotten again.
*/
FrameWindow {
    id: win

    /*! The signature is to be put on a page, as in Drawing.js. */
    signal chosen(drawing: var)

    // Why something could not be done, or empty.
    property string trouble: ""
    // The lines as they were drawn, in units of the paper, and whether the file has just these.
    property var lines: []
    property bool kept: false
    // What the file had when the window was opened or something was done with it.
    property bool stored: false

    readonly property string file: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share")
        + "/mgem/signature.json"

    /*! Shows the window, with the signature that was kept. */
    function open() {
        // Another window may have kept or forgotten one since.
        reading.reload();
        const drawing = Drawing.read(reading.text());
        lines = drawing ? Drawing.linesIn(drawing, Drawing.within(drawing.shape,
            [20, 20, paper.width - 40, paper.height - 40])) : [];
        kept = drawing !== null;
        // Also one that cannot be read, as what was drawn is in it.
        stored = reading.text() !== "";
        trouble = "";
        visible = true;
        paper.forceActiveFocus();
    }

    /*! Takes all lines away. What was kept stays so. */
    function clear() {
        lines = [];
        kept = false;
    }

    function give() {
        if (!lines.length)
            return;
        visible = false;
        chosen(Drawing.fitted(lines));
    }

    // Writes the file, or takes it away without a \a text.
    function store(text: string) {
        trouble = "";
        kept = text !== "";
        writing.text = text;
        writing.running = true;
    }

    title: qsTr("Draw signature")
    form: Frame.Accessory
    visible: false
    implicitWidth: 620
    implicitHeight: 420
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    onCloseRequested: visible = false
    // Closed from outside, such as by a key of the desktop.
    onClosed: visible = false

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: win.visible = false }
    Shortcut { sequences: ["Return", "Enter"]; enabled: paper.activeFocus; onActivated: win.give() }

    FileView {
        id: reading
        path: win.file
        preload: false
        blockAllReads: true
        printErrors: false
    }

    Process {
        id: writing
        property string text
        // Nothing of it stays when it cannot be written whole, or when the window is ended meanwhile.
        command: text ? ["/usr/bin/sh", "-c", 'umask 077; trap \'rm -f "$1.new"\' EXIT; trap "exit 1" HUP INT TERM; '
            + 'mkdir -p "${1%/*}" && rm -f "$1.new" && cat > "$1.new" '
            + '&& [ "$(wc -c < "$1.new")" = "$2" ] && mv "$1.new" "$1"', "sh", win.file, String(text.length)]
            : ["/usr/bin/rm", "-f", win.file, win.file + ".new"]
        stdinEnabled: true
        onStarted: {
            write(text);
            stdinEnabled = false;
        }
        onExited: code => {
            stdinEnabled = true;
            if (code) {
                win.kept = false;
                win.trouble = text ? qsTr("The signature cannot be kept.")
                    : qsTr("The signature cannot be forgotten.");
            } else {
                win.stored = text !== "";
            }
        }
    }

    Label {
        id: message
        x: 18
        y: 14
        width: parent.width - 36
        wrapMode: Text.Wrap
        text: win.trouble || qsTr("Draw your signature here with the mouse, a pen or a finger. It is a drawing, and "
            + "proves nothing about who made it. A certificate does.")
        color: win.trouble ? Theme.error : Theme.ink
    }

    Rectangle {
        id: paper
        x: 18
        y: win.pixels.snap(message.y + message.height + 12)
        width: parent.width - 36
        height: win.pixels.snap(buttons.y - y - 16)
        // Paper is white in every theme.
        color: "white"
        border.width: win.pixels.line
        border.color: Theme.ink
        activeFocusOnTab: true
        Accessible.role: Accessible.Canvas
        Accessible.name: qsTr("Paper to draw your signature on")

        Rectangle {
            x: 20
            y: win.pixels.snap(parent.height * 0.75)
            width: parent.width - 40
            height: win.pixels.line
            color: "#b0b0b0"
        }
        Ink {
            anchors.fill: parent
            strokes: win.lines.map(line => line.map(([x, y]) => [x / width, y / height]))
            pen: 3
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.CrossCursor
            preventStealing: true

            function add(x: real, y: real, first: bool) {
                const place = [Math.max(0, Math.min(width, x)), Math.max(0, Math.min(height, y))];
                const line = first ? [] : win.lines[win.lines.length - 1], last = line[line.length - 1];
                // A hand that rests adds nothing.
                if (last && Math.abs(last[0] - place[0]) + Math.abs(last[1] - place[1]) < 1)
                    return;
                if (win.lines.reduce((sum, one) => sum + one.length, 0) >= Drawing.MOST - 1)
                    return;
                win.lines = (first ? win.lines : win.lines.slice(0, -1)).concat([line.concat([place])]);
            }

            onPressed: event => {
                paper.forceActiveFocus();
                win.kept = false;
                add(event.x, event.y, true);
            }
            onPositionChanged: event => { if (win.lines.length) add(event.x, event.y, false); }
            onReleased: event => {
                // A point is a short line, or nothing would be seen of it.
                if (win.lines[win.lines.length - 1]?.length === 1)
                    add(event.x > 2 ? event.x - 1.5 : event.x + 1.5, event.y, false);
            }
        }
    }

    Row {
        id: buttons
        x: 18
        y: win.pixels.snap(parent.height - height - 18)
        spacing: 10
        Button {
            objectName: "anew"
            text: qsTr("Draw anew")
            enabled: win.lines.length > 0
            pixels: win.pixels
            onClicked: { win.clear(); paper.forceActiveFocus(); }
        }
        Button {
            objectName: "keep"
            text: win.kept ? qsTr("Kept") : qsTr("Keep")
            enabled: win.lines.length > 0 && !win.kept && !writing.running
            pixels: win.pixels
            onClicked: { win.store(JSON.stringify(Drawing.fitted(win.lines))); paper.forceActiveFocus(); }
        }
        Button {
            objectName: "forget"
            text: qsTr("Forget")
            enabled: win.stored && !writing.running
            pixels: win.pixels
            onClicked: { win.clear(); win.store(""); paper.forceActiveFocus(); }
        }
    }
    Button {
        x: use.x - width - 14
        y: use.y
        text: qsTr("Cancel")
        pixels: win.pixels
        onClicked: win.visible = false
    }
    Button {
        id: use
        objectName: "use"
        x: win.pixels.snap(parent.width - width - 21)
        y: buttons.y
        text: qsTr("Place")
        primary: true
        enabled: win.lines.length > 0
        pixels: win.pixels
        onClicked: win.give()
    }
}
