// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*!
    A box for each zone of the menu bar and one for what is not shown, with a chip for each part. A part is dragged
    between them and within one, or chosen with the arrows and moved with Shift and the arrows. It says where a part is
    to go and shows \l layout. A gap that goes to "hidden" is deleted, also with the Delete key.
*/
Item {
    id: places

    /*! What is in each zone, as Look.barLayout returns it. */
    required property var layout
    /*! Returns what a part is called. */
    required property var nameOf
    /*! The part that is chosen. */
    property string selected: "clock"
    /*! Whether it is marked as what was searched for. */
    property bool lit: false
    property PixelGrid pixels: PixelGrid {}

    /*! \a part is to stand in \a zone before \a before, or at its end when that is empty. */
    signal moved(part: string, zone: string, before: string)

    readonly property var zones: ["left", "centre", "right", "hidden"]
    readonly property var titles: ({ left: qsTr("Left"), centre: qsTr("Centre"), right: qsTr("Right"),
        hidden: qsTr("Not shown") })
    /*! The zone of the chosen part, and its place in it. */
    readonly property string zone: zones.find(name => layout[name].includes(selected)) ?? "right"
    readonly property int place: layout[zone].indexOf(selected)

    /*! How narrow a box can be. */
    readonly property real boxWidth: pixels.snap(Theme.fontSize * 13)
    readonly property real gap: pixels.snap(Theme.fontSize)
    /*! How wide all four are side by side. */
    readonly property real wanted: 4 * boxWidth + 3 * gap
    readonly property int columns: width >= wanted ? 4 : width >= 2 * boxWidth + gap ? 2 : 1
    readonly property real chipHeight: pixels.snap(Theme.fontSize + 16)
    readonly property real chipGap: pixels.snap(6)
    // All boxes are as high as the fullest one needs, with room for one more.
    readonly property int most: Math.max(...zones.map(name => layout[name].length + (name === "left" ? 1 : 0))) + 1

    // The part that is dragged and where it would land.
    property string dragged: ""
    property var target: null
    // Whether the chip of the chosen part takes the keyboard when it is made anew.
    property bool keeps: false

    implicitHeight: boxes.height

    /*! Chooses \a part. Where a chip has the keyboard, it goes to the chip of that part. */
    function select(part: string) {
        if (zones.some(zone => layout[zone].some(other => chipOf(other)?.activeFocus)))
            chipOf(part)?.forceActiveFocus();
        selected = part;
    }

    // The chosen part can be taken away from outside, as a gap is by the usual places.
    onLayoutChanged: if (!zones.some(zone => layout[zone].includes(selected))) selected = "clock"

    /*! Moves the chosen part to \a zone, at \a place in it. */
    function send(zone: string, place: int) {
        const part = selected, others = layout[zone].filter(other => other !== part);
        // A gap that is deleted leaves the one beside it chosen, before its chip is gone.
        if (zone === "hidden" && Look.isGap(part)) {
            const around = layout[places.zone];
            choose(around[places.place + 1] ?? around[places.place - 1] ?? "clock");
        }
        keeps = chipOf(selected)?.activeFocus ?? false;
        moved(part, zone, others[Math.max(0, place)] ?? "");
        keeps = false;
    }

    function chipOf(part: string): Item {
        for (let number = 0; number < columnsOf.count; number++) {
            const chips = columnsOf.itemAt(number)?.chips;
            for (let place = 0; place < (chips?.count ?? 0); place++)
                if (chips.itemAt(place)?.part === part)
                    return chips.itemAt(place);
        }
        return null;
    }

    function choose(part: var) {
        if (part === undefined)
            return;
        // The keyboard first: the chip that has it cannot be left out of Tab's way.
        chipOf(part)?.forceActiveFocus();
        select(part);
    }

    // Up and down within a box, left and right to the next that has something, at about the same height.
    function step(key: int) {
        if (key === Qt.Key_Up || key === Qt.Key_Down) {
            choose(layout[zone][place + (key === Qt.Key_Up ? -1 : 1)]);
            return;
        }
        const by = key === Qt.Key_Left ? -1 : 1;
        for (let next = zones.indexOf(zone) + by; next >= 0 && next < zones.length; next += by) {
            const parts = layout[zones[next]];
            if (parts.length > 0) {
                choose(parts[Math.min(place, parts.length - 1)]);
                return;
            }
        }
    }

    function shift(key: int) {
        if (key === Qt.Key_Up && place > 0)
            send(zone, place - 1);
        else if (key === Qt.Key_Down && place < layout[zone].length - 1)
            send(zone, place + 1);
        else if (key === Qt.Key_Left || key === Qt.Key_Right) {
            const next = zones[zones.indexOf(zone) + (key === Qt.Key_Left ? -1 : 1)];
            if (next)
                send(next, Math.min(place, layout[next].length));
        }
    }

    // Where a part that is dragged to this point would land, or null outside the boxes.
    function landing(x: real, y: real): var {
        for (let number = 0; number < columnsOf.count; number++) {
            const column = columnsOf.itemAt(number), at = column.box.mapFromItem(places, x, y);
            if (!column.box.contains(at))
                continue;
            const chips = [];
            for (let place = 0; place < column.chips.count; place++)
                if (column.chips.itemAt(place).part !== dragged)
                    chips.push(column.chips.itemAt(place));
            const before = chips.findIndex(chip => at.y < chip.y + chip.height / 2);
            const index = before < 0 ? chips.length : before;
            const above = index > 0 ? chips[index - 1] : null;
            const top = above ? above.y + above.height + chipGap / 2
                : (chips[0]?.y ?? chipGap + (column.zone === "left" ? chipHeight + chipGap : 0)) - chipGap / 2;
            return { zone: column.zone, place: index, line: column.box.mapToItem(places, 0, top) };
        }
        return null;
    }

    function drop() {
        const found = target;
        dragged = "";
        target = null;
        if (found)
            send(found.zone, found.place);
    }

    component Handle: Column {
        id: bars
        property color ink
        spacing: places.pixels.snap(3)
        Repeater {
            model: 3
            Rectangle {
                width: places.pixels.snap(12)
                height: places.pixels.line
                color: bars.ink
            }
        }
    }

    component Face: Rectangle {
        id: face
        property string text
        property bool chosen: false
        readonly property color ink: chosen ? Theme.accentInk : Theme.ink

        height: places.chipHeight
        radius: 5
        color: chosen ? Theme.accent : Theme.paper
        border.width: places.pixels.line
        border.color: Theme.ink

        Label {
            x: places.pixels.snap(10)
            y: places.pixels.snap((parent.height - height) / 2)
            width: handle.x - x - 4
            elide: Text.ElideRight
            text: face.text
            color: face.ink
        }
        Handle {
            id: handle
            x: places.pixels.snap(parent.width - width - 10)
            y: places.pixels.snap((parent.height - height) / 2)
            ink: face.ink
        }
    }

    component Chip: Face {
        id: chip

        required property string part
        required property int index
        required property string from

        objectName: "part-" + part
        text: places.nameOf(part)
        chosen: places.selected === part
        opacity: places.dragged === part ? 0.4 : 1
        // Tab comes to the boxes once, and the arrows go on from there.
        activeFocusOnTab: chosen

        Accessible.role: Accessible.Button
        Accessible.name: qsTr("%1, %2, %3 of %4").arg(text).arg(places.titles[from]).arg(index + 1)
            .arg(places.layout[from].length)
        Accessible.description: qsTr("The arrows choose, Shift and the arrows move it.")
        Accessible.checkable: true
        Accessible.checked: chosen
        Accessible.onPressAction: places.choose(part)

        // It has the keyboard: a line under its name says so.
        Rectangle {
            visible: chip.activeFocus
            x: places.pixels.snap(10)
            y: places.pixels.snap(parent.height - 6)
            width: places.pixels.snap(parent.width / 3)
            height: places.pixels.line
            color: chip.ink
        }

        onActiveFocusChanged: if (activeFocus) places.select(part)
        Component.onCompleted: if (places.keeps && places.selected === part) forceActiveFocus()

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Delete && Look.isGap(part)) {
                event.accepted = true;
                places.send("hidden", 0);
                return;
            }
            if (![Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right].includes(event.key))
                return;
            event.accepted = true;
            if (event.modifiers & Qt.ShiftModifier)
                places.shift(event.key);
            else
                places.step(event.key);
        }

        MouseArea {
            anchors.fill: parent
            preventStealing: true
            property point from

            onPressed: mouse => {
                from = Qt.point(mouse.x, mouse.y);
                places.choose(chip.part);
            }
            onPositionChanged: mouse => {
                if (places.dragged === "" && Math.abs(mouse.x - from.x) + Math.abs(mouse.y - from.y) < 8)
                    return;
                places.dragged = chip.part;
                const at = mapToItem(places, mouse.x, mouse.y);
                ghost.x = at.x - from.x;
                ghost.y = at.y - from.y;
                places.target = places.landing(at.x, at.y);
            }
            onReleased: if (places.dragged !== "") places.drop()
            onCanceled: {
                places.dragged = "";
                places.target = null;
            }
        }
    }

    Grid {
        id: boxes
        width: parent.width
        columns: places.columns
        columnSpacing: places.gap
        rowSpacing: places.gap

        Repeater {
            id: columnsOf
            model: places.zones

            Column {
                id: column

                required property string modelData
                readonly property string zone: modelData
                readonly property alias box: box
                readonly property alias chips: chips

                width: places.pixels.snap((places.width - (places.columns - 1) * places.gap) / places.columns
                    - 0.5 / places.pixels.ratio)
                spacing: 8

                Label {
                    text: places.titles[column.zone]
                    font.bold: true
                    Accessible.role: Accessible.Heading
                }

                Rectangle {
                    id: box
                    objectName: "box-" + column.zone
                    width: parent.width
                    height: places.most * (places.chipHeight + places.chipGap) + places.chipGap
                    radius: Theme.corner
                    color: "transparent"
                    border.width: places.pixels.line
                    border.color: Theme.dim

                    // The menus, which stay where they are.
                    Label {
                        visible: column.zone === "left"
                        x: places.chipGap + places.pixels.snap(10)
                        y: places.chipGap + places.pixels.snap((places.chipHeight - height) / 2)
                        text: qsTr("Menus")
                        color: Theme.dim
                    }

                    Repeater {
                        id: chips
                        model: places.layout[column.zone]
                        Chip {
                            required property string modelData
                            part: modelData
                            from: column.zone
                            x: places.chipGap
                            y: places.chipGap + (index + (column.zone === "left" ? 1 : 0))
                                * (places.chipHeight + places.chipGap)
                            width: box.width - 2 * x
                        }
                    }
                }
            }
        }
    }

    // Where what is dragged will land.
    Rectangle {
        objectName: "landing"
        visible: places.target !== null
        x: (places.target?.line.x ?? 0) + places.chipGap
        y: places.pixels.snap((places.target?.line.y ?? 0) - height / 2)
        width: places.boxWidth - 2 * places.chipGap
        height: places.pixels.snap(4)
        radius: height / 2
        color: Theme.accent
    }

    Face {
        id: ghost
        visible: places.dragged !== ""
        width: places.boxWidth - 2 * places.chipGap
        text: places.dragged === "" ? "" : places.nameOf(places.dragged)
        chosen: true
        Accessible.ignored: true
    }
}
