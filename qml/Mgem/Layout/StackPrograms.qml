// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "Stacks.js" as Stacks

/*!
    A window with the programs of a stack in a layout, in the order of its title. Some can be added, taken out and
    moved, and one is marked as the one in front. Nothing is changed before OK.
*/
FrameWindow {
    id: list

    /*! The programs there are, as ProgramList has them. */
    property var installed: []
    /*! Returns what is known of the program with an id, in the form that LayoutWindow.programs has. */
    required property var known
    /*! What the window of the layout is called. */
    property string called

    /*! This stack is wanted, in the form that StripLayouts.js has one. */
    signal changed(stack: var)

    // The stack with what was changed, by the ids of its programs, and how many it can have.
    property var stack: ({ programs: [], front: 0 })
    property int most: 0
    readonly property alias lit: rows.currentIndex
    readonly property int count: stack.programs.length

    /*! Shows the window with a \a stack, which can have \a most programs. */
    function ask(stack: var, most: int) {
        list.most = most;
        put(stack, stack.front);
        visible = true;
        rows.forceActiveFocus();
    }

    // Shows another stack, with one of its programs lit, or the last one.
    function put(stack: var, lit: int) {
        list.stack = stack;
        rows.currentIndex = Math.min(lit, count - 1);
        rows.positionViewAtIndex(Math.max(0, rows.currentIndex), ListView.Contain);
    }

    function takeOut() {
        if (lit >= 0)
            put(Stacks.without(stack, lit), lit);
    }

    function move(by: int) {
        if (lit >= 0 && lit + by >= 0 && lit + by < count)
            put(Stacks.moved(stack, lit, by), lit + by);
    }

    function bringForward() {
        if (lit >= 0)
            stack = { programs: stack.programs, front: lit };
    }

    function finish() {
        visible = false;
        changed(stack);
    }

    visible: false
    title: qsTr("Stack in window %1").arg(called)
    form: Frame.Accessory
    implicitWidth: pixels.snap(Theme.fontSize * 32)
    implicitHeight: ok.y + ok.height + Theme.fontSize + 14 + 18
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    paged: rows
    onCloseRequested: visible = false
    // Closed from outside, such as by a key of the desktop.
    onClosed: visible = false
    onVisibleChanged: if (!visible) adding.visible = false

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: list.visible = false }
    Shortcut { sequences: [StandardKey.New]; enabled: more.enabled; onActivated: adding.ask("") }

    ProgramChoice {
        id: adding
        parentWindow: list
        several: true
        title: qsTr("Add to the stack in window %1").arg(list.called)
        programs: list.installed
        free: list.count < list.most
        words: (list.count === 0 ? qsTr("In the stack: nothing yet.")
            : qsTr("In the stack: %1.").arg(list.stack.programs.map(id => list.known(id).name).join(", "))) + " "
            + (free ? qsTr("Room for %1 more.").arg(list.most - list.count) : qsTr("There is no room for more."))
        onChosen: id => list.put(Stacks.added(list.stack, id), list.count)
    }

    Label {
        id: words
        x: 18
        y: 16
        width: parent.width - 36
        wrapMode: Text.Wrap
        text: qsTr("In the order of the title. The one with the dot is in front.")
    }
    Rectangle {
        x: rows.x - border.width
        y: rows.y - border.width
        width: rows.width + 2 * border.width
        height: rows.height + 2 * border.width
        color: Theme.paper
        border.width: list.pixels.line
        border.color: Theme.ink
    }
    ListView {
        id: rows
        objectName: "programs"
        readonly property real rowHeight: list.pixels.snap(Theme.fontSize + 18)

        /*! Chooses the one a page further down, or up with \a by -1. Returns whether there is another. */
        function page(by: int): bool {
            const next = PageKeys.further(currentIndex, by * PageKeys.rows(height, rowHeight), count);
            if (next < 0 || next === currentIndex)
                return false;
            currentIndex = next;
            return true;
        }

        x: 18 + list.pixels.line
        y: list.pixels.snap(words.y + words.height + 10)
        width: list.pixels.snap(parent.width - 2 * x)
        height: 8 * rowHeight
        clip: true
        activeFocusOnTab: true
        keyNavigationEnabled: true
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 0
        model: list.count

        Accessible.role: Accessible.List
        Accessible.name: list.title

        Keys.onPressed: event => {
            const controlled = event.modifiers === Qt.ControlModifier;
            const act = {
                [Qt.Key_Space]: () => list.bringForward(), [Qt.Key_Delete]: () => list.takeOut(),
                [Qt.Key_Return]: () => list.finish(), [Qt.Key_Enter]: () => list.finish(),
                [Qt.Key_Home]: () => currentIndex = Math.min(0, count - 1),
                [Qt.Key_End]: () => currentIndex = count - 1,
                [Qt.Key_Up]: controlled ? () => list.move(-1) : undefined,
                [Qt.Key_Down]: controlled ? () => list.move(1) : undefined
            }[event.key];
            event.accepted = act !== undefined;
            // The Return that opened this window can still be held.
            if (act && !(event.isAutoRepeat && [Qt.Key_Return, Qt.Key_Enter].includes(event.key)))
                act();
        }

        delegate: Rectangle {
            id: row
            required property int index
            readonly property var program: list.known(list.stack.programs[index] ?? "")
            readonly property bool front: index === list.stack.front
            readonly property bool lit: ListView.isCurrentItem
            readonly property color ink: lit ? Theme.accentInk : Theme.ink

            objectName: "program" + index
            width: rows.width
            height: rows.rowHeight
            color: Theme.paper

            Accessible.role: Accessible.ListItem
            Accessible.name: [name.text].concat(front ? qsTr("In front") : []).join(", ")
            Accessible.selected: lit

            SelectionFill {
                anchors.fill: parent
                visible: row.lit
                pixels: list.pixels
            }
            Rectangle {
                objectName: "dot"
                visible: row.front
                x: 12
                y: list.pixels.snap((parent.height - height) / 2)
                width: list.pixels.snap(8)
                height: width
                radius: width / 2
                color: row.ink
            }
            Label {
                x: 30
                y: list.pixels.snap((parent.height - height) / 2)
                text: String(row.index + 1)
                color: row.lit ? Theme.accentInk : Theme.dim
            }
            Icon {
                x: list.pixels.snap(34 + Theme.fontSize * 1.7)
                y: list.pixels.snap((parent.height - height) / 2)
                size: 24
                name: row.program?.icon ?? ""
                picture: row.program?.picture ?? ""
                ratio: list.pixels.ratio
                ink: row.ink
                paper: row.lit ? Theme.accent : Theme.paper
            }
            Label {
                id: name
                x: list.pixels.snap(66 + Theme.fontSize * 1.7)
                y: list.pixels.snap((parent.height - height) / 2)
                width: parent.width - x - 12
                elide: Text.ElideRight
                text: row.program?.missing ? qsTr("not installed: %1").arg(row.program.name) : row.program?.name ?? ""
                color: row.program?.missing && !row.lit ? Theme.warning : row.ink
            }
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    rows.forceActiveFocus();
                    rows.currentIndex = row.index;
                }
                onDoubleClicked: list.bringForward()
            }
        }

        Label {
            x: 12
            y: 8
            width: parent.width - 24
            visible: rows.count === 0
            wrapMode: Text.Wrap
            text: qsTr("No programs. The first window that comes here begins the stack.")
        }
    }
    ScrollBar {
        x: rows.x + rows.width - width - 5
        y: rows.y + 5
        height: rows.height - 10
        overlay: true
        flickable: rows
        pixels: list.pixels
    }

    component Push: Button { pixels: list.pixels }
    Flow {
        id: buttons
        x: 18
        y: list.pixels.snap(rows.y + rows.height + 11)
        width: parent.width - 36
        spacing: 8
        Push { id: more; objectName: "add"; text: qsTr("Add..."); enabled: adding.free; onClicked: adding.ask("") }
        Push { objectName: "out"; text: qsTr("Take out"); enabled: list.lit >= 0; onClicked: list.takeOut() }
        Push { objectName: "up"; text: qsTr("Move up"); enabled: list.lit > 0; onClicked: list.move(-1) }
        Push {
            objectName: "down"
            text: qsTr("Move down")
            enabled: list.lit >= 0 && list.lit < list.count - 1
            onClicked: list.move(1)
        }
    }
    Label {
        id: keys
        x: 18
        y: list.pixels.snap(buttons.y + buttons.height + 12)
        width: parent.width - 36
        wrapMode: Text.Wrap
        color: Theme.dim
        font.pixelSize: Theme.smallFontSize
        text: qsTr("Space: in front. Ctrl+Up and Ctrl+Down: move. Delete: take out. Ctrl+N: add.")
    }
    Push {
        objectName: "cancel"
        x: ok.x - width - 14
        y: ok.y
        text: qsTr("Cancel")
        onClicked: list.visible = false
    }
    Push {
        id: ok
        objectName: "ok"
        x: list.pixels.snap(parent.width - width - 21)
        y: list.pixels.snap(keys.y + keys.height + 16)
        text: qsTr("OK")
        primary: true
        onClicked: list.finish()
    }
}
