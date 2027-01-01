// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit
import "Stacks.js" as Stacks

/*!
    A layout drawn large: the screen, the windows on it with their programs, and a grip on each border between two. A
    grip is dragged, or moved with the arrows when it has the keyboard. The picture itself takes the keyboard after
    them: the arrows choose a window, Return asks for its program, and Alt+H and Alt+L bring the one before or after in
    a stack to the front. It only says what was asked for.
*/
Item {
    id: editor

    /*! The layout, as StripLayouts.js has it. */
    property var layout: ({ widths: [] })
    /*! What is known of the program of each window, in the form that LayoutWindow.programs has. */
    property var programs: []
    /*! The stack in each window, null for none: its \c programs, as above, and the number of the one in \c front. */
    property var stacks: []
    /*! The number of the chosen window, which is drawn as the one in use. */
    property int chosen: 0
    /*! The colour of the desk. */
    property color desk
    property PixelGrid pixels: PixelGrid {}

    /*! A border is being dragged, and the layout would be this one, or as it was with null. */
    signal tried(layout: var)
    /*! This layout is wanted. */
    signal wanted(layout: var)
    /*! Another \a window was chosen, by its number. */
    signal picked(window: int)
    /*! The program of the chosen window is to be changed, or the programs of its stack. */
    signal asked
    /*! Another program of the stack in a \a window is to be in front, by its number there. */
    signal turned(window: int, front: int)

    readonly property var widths: layout.widths
    readonly property var windows: StripLayouts.windowsOf(layout)
    // The last window of each place but the last one, and those with another below them.
    readonly property var uprights: windows.map((_, window) => window)
        .filter(window => windows[window + 1]?.place > windows[window].place)
    readonly property var levels: windows.map((_, window) => window)
        .filter(window => windows[window + 1]?.place === windows[window].place)

    // Where a place begins, and the end of the last one.
    function edge(place: int): real {
        return pixels.snap(width * widths.slice(0, place).reduce((all, one) => all + one, 0) / 100);
    }

    // Where a window begins from the top, or with one row more where it ends.
    function above(window: var, more: int): real {
        return pixels.snap(height * windows.filter(one => one.place === window.place && one.row < window.row + more)
            .reduce((all, one) => all + one.height, 0) / 100);
    }

    // Chooses the window so many places to the right and rows below the chosen one, as far as there is one.
    function go(places: int, rows: int) {
        const from = windows[chosen];
        if (from)
            picked(StripLayouts.windowAt(layout, from.place + places, from.row + rows));
    }

    // Brings the program so many further in the chosen stack to the front, as far as there is one.
    function turn(by: int) {
        const stack = stacks[chosen], next = (stack?.front ?? 0) + by;
        if (stack?.programs[next])
            turned(chosen, next);
    }

    function want(next: var) {
        if (!StripLayouts.alike(next, layout))
            wanted(next);
    }

    Rectangle {
        anchors.fill: parent
        color: editor.desk
        border.width: editor.pixels.line
        border.color: Theme.ink
    }

    Repeater {
        model: editor.windows.length
        Rectangle {
            id: place
            required property int index
            readonly property var window: editor.windows[index] ?? { place: 0, row: 0, height: 100, name: "" }
            readonly property bool parted: window.height < 100
            readonly property bool picked: index === editor.chosen
            readonly property var program: editor.programs[index] ?? null
            readonly property var stack: editor.stacks[index] ?? null
            readonly property var names: stack?.programs.map(one => one.name) ?? []
            // Whether the program has room under the number.
            readonly property bool roomy: height - title.y > number.height + icon.height + 14
            x: editor.edge(window.place) + editor.pixels.snap(4)
            y: editor.above(window, 0) + editor.pixels.snap(4)
            width: editor.edge(window.place + 1) - editor.pixels.snap(4) - x
            height: editor.above(window, 1) - editor.pixels.snap(4) - y
            // A low one has no title, only its name and height on one line. The chosen one is then filled.
            readonly property bool low: height < Theme.fontSize * 5
            readonly property bool filled: low && picked
            radius: Math.min(Theme.corner, width / 3, height / 3)
            color: filled ? Theme.accent : Theme.paper
            border.width: editor.pixels.line
            border.color: Theme.ink

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    all.forceActiveFocus();
                    editor.picked(place.index);
                }
                onDoubleClicked: editor.asked()
            }
            TitleBand {
                objectName: "title" + place.index
                x: editor.pixels.snap(8)
                y: editor.pixels.snap((title.y - height) / 2)
                width: parent.width - 2 * x
                visible: !place.low && place.names.length === 0 && width > Theme.fontSize * 1.5
                style: "lines"
                focused: place.picked && width > Theme.fontSize * (place.stack ? 5 : 3)
                title: !place.stack ? place.window.name : width > Theme.fontSize * 3 ? qsTr("Stack") : ""
                pixels: editor.pixels
            }
            // The shared title of a stack. A low place has only its lines: beside its number, or under it where that is
            // narrow, if there is room for both.
            StackBand {
                readonly property bool beside: parent.width > Theme.fontSize * 12
                readonly property bool under: parent.height > number.height + 2 * 8
                objectName: "stack" + place.index
                visible: place.names.length > 0 && width > 16 && (!place.low || beside || under)
                x: !place.low ? editor.pixels.line : beside ? editor.pixels.snap(number.x + number.width + 8) : 2
                y: !place.low ? editor.pixels.line : beside ? 0 : editor.pixels.snap(parent.height - height - 1)
                width: parent.width - x - (!place.low ? editor.pixels.line : beside ? 4 : 2)
                height: !place.low ? title.y - editor.pixels.line : beside ? parent.height : 6
                names: place.names
                front: place.stack?.front ?? 0
                chosen: place.picked
                ink: place.filled ? Theme.accentInk : Theme.ink
                ruler: place.low
                pixels: editor.pixels
                onPressed: front => {
                    all.forceActiveFocus();
                    editor.picked(place.index);
                    editor.turned(place.index, front);
                }
                onAsked: editor.asked()
            }
            Rectangle {
                id: title
                visible: !place.low
                y: place.low ? 0 : editor.pixels.snap(Theme.fontSize + 14)
                width: parent.width
                height: editor.pixels.line
                color: Theme.ink
            }
            Label {
                id: number
                objectName: "number" + place.index
                readonly property int part: place.parted ? place.window.height
                    : editor.widths[place.window.place] ?? 0
                readonly property bool narrow: parent.width < Theme.fontSize * 5
                // Beside the grips where they would lie on it.
                x: editor.pixels.snap(place.height < Theme.fontSize * 2.5 && !narrow || place.low && place.stack
                    && parent.width > Theme.fontSize * 12 ? 8 : (parent.width - width) / 2)
                y: editor.pixels.snap((parent.height + title.y - height
                    - (place.program !== null && place.roomy ? icon.height + 6 : 0)
                    - (more.visible ? more.height + 2 : 0)) / 2)
                color: place.filled ? Theme.accentInk : Theme.ink
                text: place.low ? (narrow ? place.window.name : place.window.name + " " + part + "%") : narrow ? part
                    : place.parted && parent.width > Theme.fontSize * 9 ? qsTr("%1% high").arg(part) : part + "%"
                font.pixelSize: place.low ? Math.min(Theme.fontSize, Math.max(8, parent.height * 0.7))
                    : narrow ? Theme.smallFontSize : Math.round(Theme.fontSize * (place.parted ? 1.3 : 1.6))
            }
            // The program, as far as there is room. The row under the picture has it in full.
            Icon {
                id: icon
                visible: place.program !== null && place.program.icon !== "" && place.roomy && parent.width > width + 6
                x: editor.pixels.snap(name.visible ? name.x - width - 6 : (parent.width - width) / 2)
                y: editor.pixels.snap(number.y + number.height + 6)
                size: 24
                name: place.program?.icon ?? ""
                picture: place.program?.picture ?? ""
                ratio: editor.pixels.ratio
            }
            Label {
                id: name
                objectName: "name" + place.index
                // Between the grips at both sides, with the icon before it.
                readonly property real beside: icon.visible ? icon.width + 6 : 0
                readonly property real room: parent.width - 24 - beside
                visible: text !== "" && place.roomy && room > Theme.fontSize * 2
                x: editor.pixels.snap((parent.width - width + beside) / 2)
                y: editor.pixels.snap(number.y + number.height + 6 + (icon.height - height) / 2)
                width: Math.min(implicitWidth, room)
                elide: Text.ElideRight
                color: place.program?.missing ? Theme.warning : Theme.ink
                text: place.program?.name ?? ""
            }
            // How many are behind it in a stack.
            Label {
                id: more
                objectName: "more" + place.index
                visible: text !== "" && place.roomy && parent.width > width + 24
                    && parent.height - title.y > number.height + icon.height + height + 22
                x: editor.pixels.snap((parent.width - width) / 2)
                y: editor.pixels.snap(number.y + number.height + 6 + (place.program !== null ? icon.height + 2 : 0))
                color: Theme.dim
                text: place.stack && place.names.length === 0 ? qsTr("no programs")
                    : place.names.length > 1 ? qsTr("and %1 more").arg(place.names.length - 1) : ""
            }
        }
    }

    Repeater {
        model: editor.uprights.length
        BorderGrip {
            readonly property int window: editor.uprights[index] ?? 0
            readonly property int place: editor.windows[window]?.place ?? 0
            objectName: "grip" + index
            x: editor.edge(place + 1) - editor.pixels.snap(6)
            y: editor.pixels.snap((editor.height + Theme.fontSize + 14 - height) / 2)
            name: qsTr("Border between %1 and %2").arg(place + 1).arg(place + 2)
            moved: (layout, by) => StripLayouts.edited(layout, StripLayouts.dragged(layout.widths, place, by))
        }
    }
    Repeater {
        model: editor.levels.length
        BorderGrip {
            readonly property int window: editor.levels[index] ?? 0
            readonly property var upper: editor.windows[window] ?? { place: 0, row: 0, name: "" }
            readonly property real room: editor.edge(upper.place + 1) - editor.edge(upper.place)
            objectName: "level" + index
            level: true
            length: Math.min(44, room / 4)
            x: editor.pixels.snap(editor.edge(upper.place) + (room - width) / 2)
            y: editor.above(upper, 1) - editor.pixels.snap(6)
            name: qsTr("Border between %1 and %2").arg(upper.name).arg(editor.windows[window + 1]?.name ?? "")
            moved: (layout, by) => StripLayouts.lowered(layout, window, by)
        }
    }

    // A handle on a border between two windows, upright or, between two above each other, level.
    component BorderGrip: Item {
        id: grip
        required property int index
        property bool level: false
        property real length: 44
        property string name
        // Returns a layout with the border moved by some percents.
        property var moved: (layout, by) => layout
        readonly property bool held: area.pressed || activeFocus

        function step(key: bool, by: int) {
            if (key)
                editor.want(moved(editor.layout, by));
        }

        z: 1
        width: editor.pixels.snap(level ? length : 12)
        height: editor.pixels.snap(level ? 12 : length)
        activeFocusOnTab: true

        Accessible.role: Accessible.Slider
        Accessible.name: name
        Accessible.focusable: true
        Accessible.onIncreaseAction: step(true, 1)
        Accessible.onDecreaseAction: step(true, -1)
        Keys.onLeftPressed: step(!level, -1)
        Keys.onRightPressed: step(!level, 1)
        Keys.onUpPressed: step(level, -1)
        Keys.onDownPressed: step(level, 1)

        Rectangle {
            anchors.fill: parent
            radius: Math.min(width, height) / 2
            color: grip.held ? Theme.ink : Theme.paper
            border.width: editor.pixels.line
            border.color: Theme.ink
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    readonly property real along: editor.pixels.snap(Math.min(13, grip.length / 4))
                    readonly property real across: editor.pixels.snap(4 + 3 * index)
                    x: grip.level ? along : across
                    y: grip.level ? across : along
                    width: grip.level ? grip.width - 2 * along : editor.pixels.line
                    height: grip.level ? editor.pixels.line : grip.height - 2 * along
                    color: grip.held ? Theme.paper : Theme.ink
                }
            }
        }
        MouseArea {
            id: area
            // The layout when the border was taken hold of, and where that was, in percent.
            property var before: null
            property real from: 0

            function at(mouse: var): real {
                const there = mapToItem(editor, mouse.x, mouse.y);
                return grip.level ? there.y / editor.height * 100 : there.x / editor.width * 100;
            }

            anchors.fill: parent
            anchors.margins: -3
            preventStealing: true
            cursorShape: grip.level ? Qt.SplitVCursor : Qt.SplitHCursor
            onPressed: mouse => {
                grip.forceActiveFocus();
                before = editor.layout;
                from = at(mouse);
            }
            onPositionChanged: mouse => editor.tried(grip.moved(before, at(mouse) - from))
            onReleased: editor.wanted(editor.layout)
            onCanceled: editor.tried(null)
        }
    }

    Item {
        id: all
        objectName: "windows"
        anchors.fill: parent
        activeFocusOnTab: true
        Accessible.role: Accessible.List
        Accessible.name: qsTr("Window %1, %2").arg(editor.windows[editor.chosen]?.name ?? "")
            .arg(Stacks.described(editor.stacks[editor.chosen] ?? null)
                || (editor.programs[editor.chosen]?.name ?? qsTr("No program")))
        Accessible.focusable: true
        Keys.onLeftPressed: editor.go(-1, 0)
        Keys.onRightPressed: editor.go(1, 0)
        Keys.onUpPressed: editor.go(0, -1)
        Keys.onDownPressed: editor.go(0, 1)
        Keys.onReturnPressed: editor.asked()
        Keys.onEnterPressed: editor.asked()
        Keys.onSpacePressed: editor.asked()
        Keys.onPressed: event => {
            const by = { [Qt.Key_H]: -1, [Qt.Key_L]: 1 }[event.key];
            event.accepted = by !== undefined && event.modifiers === Qt.AltModifier;
            if (event.accepted)
                editor.turn(by);
        }

        // Around the chosen window while the keyboard is here.
        Rectangle {
            readonly property var window: editor.windows[editor.chosen] ?? { place: 0, row: 0 }
            visible: all.activeFocus
            x: editor.edge(window.place) + editor.pixels.snap(1)
            y: editor.above(window, 0) + editor.pixels.snap(1)
            width: editor.edge(window.place + 1) - editor.pixels.snap(1) - x
            height: editor.above(window, 1) - editor.pixels.snap(1) - y
            radius: Theme.corner + 3
            color: "transparent"
            border.width: 2 * editor.pixels.line
            border.color: Theme.ink
        }
    }
}
