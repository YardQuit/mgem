// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Capture
import Mgem.Toolkit

/*!
    Chooses a part of a screen that stands still, in pixels: drawn with the mouse, a window by a click, or with the
    keyboard. What is not in the part is darker.
*/
Item {
    id: chooser

    /*! The name of the screen. */
    required property string screenName
    /*! Its size in pixels, as Parts.js has it. */
    required property var size
    /*! The windows on all screens, those in front first, as pictures.seen has them. */
    property var windows: []
    /*! Whether a window is taken with its frame. */
    property bool framed: true
    property PixelGrid pixels: PixelGrid {}

    /*! This \a part was chosen. \a window is one of \l windows when it is that window, and otherwise null. */
    signal chosen(part: var, window: var)
    /*! None is wanted. */
    signal abandoned

    /*! What is chosen so far, or null. */
    property var part: null
    // The place where the mouse was pressed, or null, and whether it has moved since.
    property var from: null
    property bool drawing: false
    // The window that Tab has gone to, by its place among those that are seen, and the one that the part is, or null.
    property int tabbed: -1
    property var taken: null

    readonly property var mine: windows.filter(window => window.screen === screenName)
    readonly property var under: area.containsMouse && !from && !part
        ? Parts.windowAt(windows, screenName, { x: area.mouseX, y: area.mouseY }) : null
    /*! What is bright: the part, or the window that a click would take. */
    readonly property var lit: part ?? (under ? partOf(under) : null)

    function partOf(window: var): var {
        return Parts.ofWindow(window, framed, pixels.ratio, size);
    }

    function press(key: int, held: int): bool {
        const next = Parts.pressed(part, key, held, size);
        if (next) {
            part = next;
            taken = null;
        } else if (key === Qt.Key_Tab || key === Qt.Key_Backtab)
            tab(key === Qt.Key_Tab ? 1 : -1);
        else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space)
            chosen(part ?? [0, 0, size[0], size[1]], taken);
        else if (key === Qt.Key_Escape)
            abandoned();
        else
            return false;
        return true;
    }

    function tab(by: int) {
        const seen = mine.filter(window => partOf(window));
        if (!seen.length)
            return;
        tabbed = tabbed < 0 ? (by > 0 ? 0 : seen.length - 1) : (tabbed + by + seen.length) % seen.length;
        taken = seen[tabbed];
        part = partOf(taken);
    }

    focus: true
    Accessible.role: Accessible.Pane
    Accessible.name: qsTr("Choose a part of the screen")
    Keys.onPressed: event => event.accepted = press(event.key, event.modifiers)

    // The part in units, which is where its pixels are.
    readonly property var box: (lit ?? [0, 0, 0, 0]).map(value => value / pixels.ratio)

    component Dark: Rectangle { color: "#000000"; opacity: 0.45 }

    Dark { width: parent.width; height: chooser.box[1] }
    Dark { y: chooser.box[1]; width: chooser.box[0]; height: chooser.box[3] }
    Dark {
        x: chooser.box[0] + chooser.box[2]
        y: chooser.box[1]
        width: parent.width - x
        height: chooser.box[3]
    }
    Dark { y: chooser.box[1] + chooser.box[3]; width: parent.width; height: parent.height - y }

    // Around the part and not in it, a dark line in a light one, so that one of them is seen on anything.
    component Around: Rectangle {
        required property int lines
        x: chooser.box[0] - lines * chooser.pixels.line
        y: chooser.box[1] - lines * chooser.pixels.line
        width: chooser.box[2] + 2 * lines * chooser.pixels.line
        height: chooser.box[3] + 2 * lines * chooser.pixels.line
        visible: chooser.lit !== null
        color: "transparent"
        border.width: chooser.pixels.line
    }
    Around { lines: 1; border.color: "#000000" }
    Around { lines: 2; border.color: "#ffffff" }

    // Words on paper, which do not take the mouse.
    component Note: Rectangle {
        property alias text: words.text
        width: chooser.pixels.snap(words.implicitWidth + 24)
        height: chooser.pixels.snap(words.implicitHeight + 14)
        radius: 6
        color: Theme.paper
        border.width: chooser.pixels.line
        border.color: Theme.ink
        Label { id: words; anchors.centerIn: parent; horizontalAlignment: Text.AlignHCenter }
    }

    Note {
        objectName: "hint"
        x: chooser.pixels.snap((parent.width - width) / 2)
        y: chooser.pixels.snap(parent.height - height - 40)
        visible: chooser.part === null && chooser.from === null
        text: qsTr("Draw a part, or click a window.\nArrows and Tab choose too, Return takes it, Escape leaves.")
    }

    Note {
        objectName: "size"
        readonly property real below: chooser.box[1] + chooser.box[3] + 8
        x: chooser.pixels.snap(Math.max(4, Math.min(parent.width - width - 4, chooser.box[0])))
        // Below the part, else above it, else in it.
        y: chooser.pixels.snap(below + height < parent.height ? below
            : chooser.box[1] - height - 8 > 0 ? chooser.box[1] - height - 8 : parent.height - height - 8)
        visible: chooser.lit !== null
        text: chooser.lit ? qsTr("%1 x %2").arg(chooser.lit[2]).arg(chooser.lit[3]) : ""
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.CrossCursor
        onPressed: event => {
            if (event.button === Qt.RightButton)
                return;
            chooser.from = { x: event.x, y: event.y };
            chooser.drawing = false;
        }
        onPositionChanged: event => {
            const from = chooser.from;
            if (!from)
                return;
            // A hand moves a little in a click.
            chooser.drawing = chooser.drawing || Math.abs(event.x - from.x) + Math.abs(event.y - from.y) > 4;
            if (chooser.drawing)
                chooser.part = Parts.between(from, event, chooser.pixels.ratio, chooser.size);
        }
        onReleased: event => {
            if (event.button === Qt.RightButton) {
                chooser.abandoned();
                return;
            }
            if (!chooser.from)
                return;
            const drawn = chooser.drawing;
            chooser.from = null;
            const place = { x: event.x, y: event.y };
            const window = drawn ? null : Parts.windowAt(chooser.windows, chooser.screenName, place);
            if (window)
                chooser.part = chooser.partOf(window);
            // A click beside all windows chooses nothing.
            if (drawn || window)
                chooser.chosen(chooser.part, window);
        }
        onCanceled: {
            chooser.from = null;
            chooser.part = null;
        }
    }
}
