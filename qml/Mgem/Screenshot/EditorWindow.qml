// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Capture
import Mgem.Files
import Mgem.Menus
import Mgem.Pictures
import Mgem.Toolkit
import "Marks.js" as Marks

/*!
    A window that cuts a picture, draws and writes on it, and covers up what is not to be seen. What is saved are the
    pixels as they are shown, so nothing is left of what was under them. A picture of the screen is replaced by that; any
    other stays as it is, and the new one goes to the pictures of the screen.
*/
FrameWindow {
    id: win

    /*! The picture, as a URI. */
    required property string picture
    /*! The path of the folder with the pictures of the screen. */
    required property string folder
    /*! The path of a folder in memory for what is read and written, which goes with the program. */
    required property string work

    /*! The window is done with. */
    signal finished

    property var history: Marks.nothing
    // The marks that the file has.
    property var saved: []
    readonly property bool changed: !Marks.same(history.done, saved)

    /*! What the mouse does: "cut", "line", "arrow", "text" or "cover". */
    property string tool: "arrow"
    property string colour: colours[0].value
    /*! How broad lines are and how large text is: 1, 2 or 3. */
    property int breadth: 2
    readonly property var colours: [
        { name: qsTr("Red"), value: "#d02020" }, { name: qsTr("Yellow"), value: "#f0c000" },
        { name: qsTr("Green"), value: "#208030" }, { name: qsTr("Blue"), value: "#2050c0" },
        { name: qsTr("Black"), value: "#000000" }, { name: qsTr("White"), value: "#ffffff" }
    ]
    // As on the screen that the window is on, since that is where most pictures come from.
    readonly property int penWidth: Math.round([2, 4, 8][breadth - 1] * devicePixelRatio)
    readonly property int textSize: Math.round([14, 22, 36][breadth - 1] * devicePixelRatio)

    // The longest side that a graphics card takes for sure, and the points that the reader hands on. A larger picture
    // would come smaller than it is, and be saved so.
    readonly property int mostSide: 16384
    readonly property int mostPoints: 60000000
    readonly property var want: ({ uri: picture, width: mostSide, height: mostSide })
    readonly property var result: reader.result(want)
    readonly property string trouble: result?.problem || (result && (Math.max(result.width, result.height) > mostSide
        || result.width * result.height > mostPoints) ? qsTr("This picture is too large to be changed here.") : "")
    readonly property var size: result?.file && !trouble ? [result.width, result.height] : [0, 0]
    readonly property bool ready: shown.ready && size[0] > 0
    readonly property var left: Marks.left(history.done, size)

    /*! Screen pixels to one of the picture, or 0 to fit the window. */
    property real zoom: 0
    readonly property real fitting: left[2] > 0 ? Math.min(1, (view.width - 24) * devicePixelRatio / left[2],
        (view.height - 24) * devicePixelRatio / left[3]) : 1
    // Units of length to one pixel of the picture.
    readonly property real enlarged: (zoom || Math.max(0.01, fitting)) / devicePixelRatio

    // The part that is being drawn or moved with the keys, for the tools that take one, or null.
    property var part: null
    // Where the mouse was pressed and where it is, in the picture, for an arrow.
    property var pull: null
    property string notice: ""
    property bool leaving: false

    // What is on the picture for as long as it is under way.
    readonly property var draft: pen.line.length > 1 ? line([pen.line.map(inPicture)])
        : tool === "arrow" && pull ? line(Marks.arrow(pull.from, pull.to, penWidth))
        : tool === "cover" && part ? { kind: "cover", part: part } : null

    function inPicture(place: var): var {
        return [left[0] + place[0] / enlarged, left[1] + place[1] / enlarged];
    }

    function line(lines: var): var {
        return { kind: "line", lines: lines, colour: colour, width: penWidth };
    }

    function add(mark: var) {
        notice = "";
        history = Marks.add(history, mark);
    }

    function use(name: string) {
        writing.end();
        part = null;
        tool = name;
        canvas.forceActiveFocus();
    }

    /*! Puts the part that was drawn on the picture, or cuts that to it. */
    function settle() {
        const done = part;
        part = null;
        if (done)
            add({ kind: tool, part: done });
    }

    // A part of what is left of the picture, from one that begins there at 0, or the other way.
    function shifted(one: var, by: int): var {
        return one ? [one[0] + by * left[0], one[1] + by * left[1], one[2], one[3]] : null;
    }

    function press(key: int, held: int): bool {
        const next = ["cut", "cover"].includes(tool) ? Parts.pressed(shifted(part, -1), key, held, [left[2], left[3]]) : undefined;
        if (next)
            part = shifted(next, 1);
        else if ((key === Qt.Key_Return || key === Qt.Key_Enter) && part)
            settle();
        else if (key === Qt.Key_Escape && part)
            part = null;
        else
            return false;
        return true;
    }

    function undo() {
        writing.end();
        notice = "";
        history = Marks.undo(history);
    }

    function redo() {
        notice = "";
        history = Marks.redo(history);
    }

    /*! Saves the picture, and copies it. */
    function save() {
        writing.end();
        if (!ready || saving.active || keeping.running)
            return;
        notice = qsTr("Saving...");
        saving.active = true;
    }

    function fail(text: string) {
        saving.active = false;
        leaving = false;
        notice = text;
    }

    function leave() {
        writing.end();
        if (keeping.running || saving.active)
            leaving = true;
        else if (changed)
            asking.visible = true;
        else
            finished();
    }

    function enlarge(to: real) {
        zoom = to === 0 ? 0 : Math.max(Math.min(0.05, fitting), Math.min(16, to));
    }

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu, editMenu, toolMenu, viewMenu]

    title: Listing.shown(Listing.nameOf(picture))
    info: notice || (trouble ? "" : !ready ? qsTr("Reading...") : part ? qsTr("%1 x %2").arg(part[2]).arg(part[3])
        : [qsTr("%1 x %2").arg(left[2]).arg(left[3]), Math.round(enlarged * devicePixelRatio * 100) + " %",
           changed ? qsTr("Not saved") : ""].filter(text => text).join("  "))
    implicitWidth: 900
    implicitHeight: 640
    minimumSize: Qt.size(320, 280)
    flickable: view
    onCloseRequested: leave()
    onClosed: finished()

    PictureReader {
        id: reader
        folder: win.work + "/read"
        wanted: [win.want]
    }

    component Tool: Button {
        required property string name
        checked: win.tool === name
        pixels: win.pixels
        onClicked: win.use(name)
    }

    // One of the colours, with a second line around the one in use.
    component Swatch: Item {
        id: swatch
        required property var modelData
        readonly property bool chosen: win.colour === modelData.value
        width: bar.rowHeight
        height: width
        activeFocusOnTab: true
        Accessible.role: Accessible.RadioButton
        Accessible.name: modelData.name
        Accessible.checked: chosen
        Accessible.onPressAction: win.colour = modelData.value
        Keys.onSpacePressed: win.colour = modelData.value
        Keys.onReturnPressed: win.colour = modelData.value

        Rectangle {
            anchors.fill: parent
            visible: swatch.chosen || swatch.activeFocus
            radius: 6
            color: "transparent"
            border.width: win.pixels.line * (swatch.chosen ? 2 : 1)
            border.color: swatch.activeFocus && !swatch.chosen ? Theme.dim : Theme.ink
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: win.pixels.snap(5)
            radius: 3
            color: swatch.modelData.value
            border.width: win.pixels.line
            border.color: Theme.ink
        }
        MouseArea { anchors.fill: parent; onClicked: win.colour = swatch.modelData.value }
    }

    Flow {
        id: bar
        readonly property real rowHeight: win.pixels.snap(Theme.fontSize + 14)
        x: 12
        y: 12
        width: parent.width - 24
        spacing: 8

        Tool { objectName: "cut"; name: "cut"; text: qsTr("Cut") }
        Tool { objectName: "line"; name: "line"; text: qsTr("Pen") }
        Tool { objectName: "arrow"; name: "arrow"; text: qsTr("Arrow") }
        Tool { objectName: "text"; name: "text"; text: qsTr("Text") }
        Tool { objectName: "cover"; name: "cover"; text: qsTr("Cover up") }
        Item { width: 8; height: 1 }
        Row { Repeater { model: win.colours; Swatch {} } }
        Item { width: 8; height: 1 }
        Repeater {
            model: [qsTr("Fine"), qsTr("Medium"), qsTr("Broad")]
            Button {
                required property string modelData
                required property int index
                text: modelData
                checked: win.breadth === index + 1
                pixels: win.pixels
                onClicked: win.breadth = index + 1
            }
        }
        Item { width: 8; height: 1 }
        Button {
            objectName: "undo"
            text: qsTr("Undo")
            enabled: win.history.done.length > 0
            pixels: win.pixels
            onClicked: win.undo()
        }
        Button {
            objectName: "save"
            text: qsTr("Save")
            enabled: win.ready && win.changed && !saving.active && !keeping.running
            pixels: win.pixels
            onClicked: win.save()
        }
    }

    Rectangle {
        id: edge
        y: win.pixels.snap(bar.y + bar.height + 12)
        width: parent.width
        height: win.pixels.line
        color: Theme.ink
    }

    Flickable {
        id: view
        y: edge.y + edge.height
        width: parent.width
        height: parent.height - y
        contentWidth: Math.max(width, canvas.width + 24)
        contentHeight: Math.max(height, canvas.height + 24)
        boundsBehavior: Flickable.StopAtBounds
        // The mouse draws.
        interactive: false
        clip: true

        WheelHandler {
            onWheel: event => {
                if (event.modifiers & Qt.ControlModifier) {
                    win.enlarge(win.enlarged * win.devicePixelRatio * Math.pow(1.25, event.angleDelta.y / 120));
                    return;
                }
                const by = (delta, angle) => delta || angle / 2;
                view.contentX = Math.max(0, Math.min(view.contentWidth - view.width,
                    view.contentX - by(event.pixelDelta.x, event.angleDelta.x)));
                view.contentY = Math.max(0, Math.min(view.contentHeight - view.height,
                    view.contentY - by(event.pixelDelta.y, event.angleDelta.y)));
            }
        }

        // Where a picture ends that has the colour of the window.
        Rectangle {
            x: canvas.x - border.width
            y: canvas.y - border.width
            width: canvas.width + 2 * border.width
            height: canvas.height + 2 * border.width
            visible: win.ready
            color: "transparent"
            border.width: win.pixels.line
            border.color: Theme.dim
        }

        Item {
            id: canvas
            objectName: "canvas"
            x: win.pixels.snap(Math.max(12, (view.width - width) / 2))
            y: win.pixels.snap(Math.max(12, (view.height - height) / 2))
            width: win.left[2] * win.enlarged
            height: win.left[3] * win.enlarged
            visible: win.ready
            clip: true
            focus: true
            // Nothing is drawn on a picture that could not be read.
            enabled: win.ready
            activeFocusOnTab: true
            Accessible.role: Accessible.Canvas
            Accessible.name: win.title
            Keys.onPressed: event => event.accepted = win.press(event.key, event.modifiers)

            MarkedPicture {
                id: shown
                x: -win.left[0] * win.enlarged
                y: -win.left[1] * win.enlarged
                source: win.trouble ? "" : win.result?.file ?? ""
                size: win.size
                marks: win.history.done
                enlarged: win.enlarged

                // What is under way changes with each movement, the rest does not.
                MarkedPicture {
                    size: win.size
                    marks: win.draft ? [win.draft] : []
                    enlarged: win.enlarged
                    bare: true
                }
                MarkText {
                    id: writing
                    objectName: "writing"
                    property var place: null

                    function begin(where: var) {
                        end();
                        place = where;
                        forceActiveFocus();
                    }
                    function end() {
                        const written = text, where = place;
                        place = null;
                        clear();
                        if (where && written.trim() !== "")
                            win.add({ kind: "text", place: where, text: written, colour: win.colour, size: win.textSize });
                        canvas.forceActiveFocus();
                    }

                    x: (place?.[0] ?? 0) * win.enlarged
                    y: (place?.[1] ?? 0) * win.enlarged
                    visible: place !== null
                    readOnly: false
                    maximumLength: 500
                    color: win.colour
                    size: win.textSize * win.enlarged
                    Keys.onReturnPressed: end()
                    Keys.onEnterPressed: end()
                    Keys.onEscapePressed: { clear(); end(); }

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -4
                        z: -1
                        color: "transparent"
                        border.width: win.pixels.line
                        border.color: win.colour
                    }
                }
            }

            // What a cut would take away.
            Repeater {
                model: {
                    if (win.tool !== "cut" || !win.part)
                        return [];
                    const [x, y, width, height] = win.shifted(win.part, -1).map(value => value * win.enlarged);
                    return [[0, 0, canvas.width, y], [0, y, x, height], [x + width, y, canvas.width - x - width, height],
                        [0, y + height, canvas.width, canvas.height - y - height]];
                }
                Rectangle {
                    required property var modelData
                    x: modelData[0]
                    y: modelData[1]
                    width: modelData[2]
                    height: modelData[3]
                    color: "#90000000"
                }
            }

            MouseArea {
                anchors.fill: parent
                enabled: win.tool !== "line"
                cursorShape: win.tool === "text" ? Qt.IBeamCursor : Qt.CrossCursor
                preventStealing: true

                function at(event: var): var {
                    return win.inPicture([Math.max(0, Math.min(width, event.x)), Math.max(0, Math.min(height, event.y))]);
                }

                onPressed: event => {
                    win.notice = "";
                    win.part = null;
                    if (win.tool === "text") {
                        const [x, y] = at(event);
                        // The middle of the letters comes where the pointer is.
                        writing.begin([x, y - win.textSize * 0.6]);
                        return;
                    }
                    canvas.forceActiveFocus();
                    win.pull = { from: at(event), to: at(event) };
                }
                onPositionChanged: event => {
                    if (!win.pull)
                        return;
                    const from = win.pull.from, to = at(event);
                    win.pull = { from: from, to: to };
                    // It keeps within what is left of the picture, whose edges are whole pixels.
                    if (win.tool !== "arrow")
                        win.part = Parts.between({ x: from[0], y: from[1] }, { x: to[0], y: to[1] }, 1,
                            [win.left[0] + win.left[2], win.left[1] + win.left[3]]);
                }
                onReleased: {
                    const pull = win.pull;
                    win.pull = null;
                    if (win.tool !== "arrow")
                        win.settle();
                    // A click is no arrow.
                    else if (pull && Math.hypot(pull.to[0] - pull.from[0], pull.to[1] - pull.from[1]) * win.enlarged > 4)
                        win.add(win.line(Marks.arrow(pull.from, pull.to, win.penWidth)));
                }
                onCanceled: {
                    win.pull = null;
                    win.part = null;
                }
            }
            PenArea {
                id: pen
                anchors.fill: parent
                enabled: win.tool === "line"
                most: Marks.mostPlaces - Marks.places(win.history.done)
                onPressed: canvas.forceActiveFocus()
                onDrawn: line => win.add(win.line([line.map(win.inPicture)]))
            }
        }
    }

    Label {
        anchors.centerIn: view
        width: Math.min(implicitWidth, parent.width - 36)
        visible: text !== ""
        text: win.trouble
        color: Theme.error
        wrapMode: Text.Wrap
    }

    // The picture with one of its pixels to one of the screen, unseen, for as long as it takes to save it.
    Loader {
        id: saving
        active: false
        opacity: 0

        sourceComponent: Item {
            id: stage
            readonly property var marks: win.history.done
            readonly property var part: win.left
            // Hyprland's scales are parts of 120, so that this many units are a whole number of pixels.
            function room(pixels: int): int {
                return Math.ceil(pixels / win.devicePixelRatio / 120) * 120;
            }

            width: room(win.size[0])
            height: room(win.size[1])

            MarkedPicture {
                source: shown.source
                size: win.size
                marks: stage.marks
                enlarged: 1 / win.devicePixelRatio
                onReadyChanged: if (ready) stage.take()
                Component.onCompleted: if (ready) stage.take()
            }

            function take() {
                const file = win.work + "/pixels.ppm";
                const begun = grabToImage(result => {
                    if (result.saveToFile(file))
                        keeping.keep(file, stage.part, stage.marks);
                    else
                        win.fail(qsTr("The picture could not be written."));
                }, Qt.size(width, height));
                if (!begun)
                    win.fail(qsTr("The picture could not be written."));
            }
        }
    }

    Process {
        id: keeping
        property var marks: []
        readonly property bool own: Listing.pathOf(win.picture).startsWith(win.folder + "/")

        function keep(file: string, part: var, now: var) {
            marks = now;
            command = ["/usr/bin/sh", "-c", 'pixels="$1"; shift; exec < "$pixels" && rm -f "$pixels" && exec "$@"', "sh", file,
                "/usr/libexec/mgem-keep-picture", own ? "over" : "new", part.join(","), own ? Listing.pathOf(win.picture) : win.folder];
            running = true;
        }

        stdout: StdioCollector { id: where }
        stderr: StdioCollector { id: problem }
        onExited: code => {
            saving.active = false;
            const told = problem.text.trim().split("\n")[0];
            if (code) {
                win.fail(qsTr("Not saved: %1").arg(told));
                return;
            }
            win.saved = marks;
            win.notice = told ? qsTr("Saved. %1").arg(told)
                : own ? qsTr("Saved and copied") : qsTr("Saved as %1 and copied").arg(Listing.nameOf(where.text.trim()));
            if (win.leaving)
                win.finished();
        }
    }

    Question {
        id: asking
        title: qsTr("Not saved")
        text: qsTr("Save the changes to this picture before it is closed?")
        answer: qsTr("Save")
        other: qsTr("Don't save")
        onAnswered: { win.leaving = true; win.save(); }
        onOthered: win.finished()
    }

    // Letters are typed while there is a text to write.
    readonly property bool typing: writing.place !== null

    component Letter: Shortcut { enabled: !win.typing }
    Letter { sequence: "C"; onActivated: win.use("cut") }
    Letter { sequence: "P"; onActivated: win.use("line") }
    Letter { sequence: "A"; onActivated: win.use("arrow") }
    Letter { sequence: "T"; onActivated: win.use("text") }
    Letter { sequence: "U"; onActivated: win.use("cover") }
    Letter { sequences: ["+", "=", "Ctrl++"]; onActivated: win.enlarge(win.enlarged * win.devicePixelRatio * 1.25) }
    Letter { sequences: ["-", "Ctrl+-"]; onActivated: win.enlarge(win.enlarged * win.devicePixelRatio * 0.8) }
    Letter { sequences: ["0", "Ctrl+0"]; onActivated: win.enlarge(0) }
    Letter { sequence: "1"; onActivated: win.enlarge(1) }
    Letter { sequences: [StandardKey.Undo]; onActivated: win.undo() }
    Letter { sequences: ["Ctrl+Y", "Ctrl+Shift+Z"]; onActivated: win.redo() }
    Shortcut { sequences: [StandardKey.Save]; onActivated: if (win.changed || win.typing) win.save() }
    Letter { sequences: [StandardKey.Cancel]; enabled: !win.typing && !win.part; onActivated: win.leave() }
    Shortcut { sequences: [StandardKey.Close]; onActivated: win.leave() }

    AppMenu {
        id: fileMenu
        title: qsTr("File")
        MenuItem { text: qsTr("Save"); keys: "^S"; enabled: win.ready && win.changed; onTriggered: win.save() }
        MenuItem { line: true }
        MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.leave() }
    }
    AppMenu {
        id: editMenu
        title: qsTr("Edit")
        MenuItem { text: qsTr("Undo"); keys: "^Z"; enabled: win.history.done.length > 0; onTriggered: win.undo() }
        MenuItem { text: qsTr("Redo"); keys: "^Y"; enabled: win.history.undone.length > 0; onTriggered: win.redo() }
    }

    component ToolItem: MenuItem {
        required property string name
        checked: win.tool === name
        onTriggered: win.use(name)
    }
    AppMenu {
        id: toolMenu
        title: qsTr("Tools")
        ToolItem { name: "cut"; text: qsTr("Cut"); keys: "C" }
        ToolItem { name: "line"; text: qsTr("Pen"); keys: "P" }
        ToolItem { name: "arrow"; text: qsTr("Arrow"); keys: "A" }
        ToolItem { name: "text"; text: qsTr("Text"); keys: "T" }
        ToolItem { name: "cover"; text: qsTr("Cover up"); keys: "U" }
    }
    AppMenu {
        id: viewMenu
        title: qsTr("View")
        role: "view"
        MenuItem { text: qsTr("Zoom in"); keys: "+"; onTriggered: win.enlarge(win.enlarged * win.devicePixelRatio * 1.25) }
        MenuItem { text: qsTr("Zoom out"); keys: "-"; onTriggered: win.enlarge(win.enlarged * win.devicePixelRatio * 0.8) }
        MenuItem { text: qsTr("Fit the window"); keys: "0"; checked: win.zoom === 0; onTriggered: win.enlarge(0) }
        MenuItem { text: qsTr("Its own size"); keys: "1"; checked: win.zoom === 1; onTriggered: win.enlarge(1) }
    }
}
